using System.Buffers.Binary;
using System.Drawing;
using System.Drawing.Imaging;
using System.Net;
using System.Net.Sockets;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Windows.Forms;

// A regular layered HWND presents explicit opaque pixels. The renderer's
// CS_OWNDC window is never made layered on this path. One frame is in flight;
// the receiver acknowledges only AFTER the UI thread presents it.
internal sealed class BitmapPresenter : NativeWindow, IDisposable
{
    readonly TcpListener listener = new(IPAddress.Loopback, 0);
    readonly CancellationTokenSource stopping = new();
    readonly System.Windows.Forms.Timer timer = new() { Interval = 15 };
    readonly string token = Convert.ToHexString(RandomNumberGenerator.GetBytes(16));
    readonly IntPtr parent, after;
    readonly Task receiver;
    TcpClient? client;
    Frame? pending;
    Dib? source, surface;
    Rectangle bounds;
    long received, presented;
    int lastError;
    string failure = "";
    public int Port => ((IPEndPoint)listener.LocalEndpoint).Port;
    public object Endpoint => new { port = Port, token };
    public string Failure => Volatile.Read(ref failure);
    public long Presented => Interlocked.Read(ref presented);
    public object Diagnostics => new { hwnd = Handle.ToInt64().ToString(),
        parent = Native.GetParent(Handle).ToInt64().ToString(),
        prev_sibling_class = Native.Class(Native.GetWindow(Handle, 3)),
        next_sibling_class = Native.Class(Native.GetWindow(Handle, 2)),
        transport = "loopback_jpeg_ack", received_frames = Interlocked.Read(ref received),
        presented_frames = Presented, last_present_error = lastError, error = Failure,
        class_style_hex = Native.GetClassLongPtr(Handle, -26).ToInt64().ToString("X"),
        layered_bit_set = (Native.GetWindowLongPtr(Handle, -20).ToInt64() & 0x80000L) != 0 };

    public object PixelEvidence()
    {
        Dib? output = source != null && source.Width == bounds.Width && source.Height == bounds.Height ? source : surface;
        var samples = new List<object>();
        if (Presented == 0 || output == null) return new { available = false, matching_samples = 0, samples };
        var screenDc = Gdi.GetDC(IntPtr.Zero);
        int matches = 0;
        try {
            foreach (var uv in new[] { (0.25, 0.25), (0.75, 0.25), (0.5, 0.5), (0.25, 0.75), (0.75, 0.75) }) {
                int x = (int)(bounds.Width * uv.Item1), y = (int)(bounds.Height * uv.Item2);
                uint expected = Gdi.GetPixel(output.Dc, x, y);
                uint actual = Gdi.GetPixel(screenDc, bounds.X + x, bounds.Y + y);
                bool match = expected != 0xFFFFFFFF && actual != 0xFFFFFFFF;
                for (int shift = 0; shift < 24; shift += 8)
                    match &= Math.Abs((int)((expected >> shift) & 255) - (int)((actual >> shift) & 255)) <= 8;
                if (match) matches++;
                samples.Add(new { x, y, expected_colorref = expected, desktop_colorref = actual, match });
            }
        } finally { Gdi.ReleaseDC(IntPtr.Zero, screenDc); }
        return new { available = true, matching_samples = matches, samples };
    }

    public BitmapPresenter(IntPtr owner, Rectangle rect, IntPtr insertAfter)
    {
        parent = owner; bounds = rect; after = insertAfter;
        try {
            CreateHandle(new CreateParams { Caption = "Moyu Pond Bitmap Surface", Parent = parent,
                ClassStyle = 0, Style = 0x40000000, ExStyle = 0x08080080,
                Width = rect.Width, Height = rect.Height });
            if ((Native.GetClassLongPtr(Handle, -26).ToInt64() & 0x60L) != 0)
                throw new InvalidOperationException("兼容显示窗意外使用了DC窗口类");
            // Never mix SetLayeredWindowAttributes with UpdateLayeredWindow.
            Reposition(rect);
            listener.Start(1);
        } catch {
            DestroyHandle(); listener.Stop(); stopping.Dispose(); timer.Dispose(); throw;
        }
        // Keep network waits/JPEG decoding off the WinForms synchronization
        // context. Only PresentPending touches the HWND and persistent GDI DCs.
        receiver = Task.Run(Receive);
        timer.Tick += (_, _) => PresentPending();
        timer.Start();
    }

    public void Reposition(Rectangle rect)
    {
        bounds = rect;
        Native.POINT p = new() { x = rect.X, y = rect.Y };
        Native.ScreenToClient(parent, ref p);
        if (!Native.SetWindowPos(Handle, after, p.x, p.y, rect.Width, rect.Height, 0x0010))
            throw new InvalidOperationException("兼容显示窗定位失败：" + Marshal.GetLastWin32Error());
    }

    async Task Receive()
    {
        try {
            // Unauthenticated local clients cannot hold the only connection.
            while (!stopping.IsCancellationRequested) {
                client = await listener.AcceptTcpClientAsync(stopping.Token);
                client.NoDelay = true;
                using var auth = CancellationTokenSource.CreateLinkedTokenSource(stopping.Token);
                auth.CancelAfter(3000);
                var supplied = new byte[32];
                bool authenticated = false;
                try {
                    await ReadExactly(client.GetStream(), supplied, auth.Token);
                    authenticated = CryptographicOperations.FixedTimeEquals(supplied, System.Text.Encoding.ASCII.GetBytes(token));
                } catch (OperationCanceledException) when (!stopping.IsCancellationRequested) { }
                catch (IOException) { }
                if (authenticated) break;
                client.Dispose(); client = null;
            }
            if (client == null) return;
            var stream = client.GetStream();
            var header = new byte[12];
            byte[]? encoded = null;
            byte[]? pixels = null;
            while (!stopping.IsCancellationRequested) {
                await ReadExactly(stream, header, stopping.Token);
                int width = BinaryPrimitives.ReadInt32LittleEndian(header.AsSpan(0, 4));
                int height = BinaryPrimitives.ReadInt32LittleEndian(header.AsSpan(4, 4));
                int encodedLength = BinaryPrimitives.ReadInt32LittleEndian(header.AsSpan(8, 4));
                if (width < 1 || height < 1 || width > 8192 || height > 8192 || (long)width * height * 4 > 64 * 1024 * 1024)
                    throw new InvalidDataException("兼容显示帧尺寸无效");
                if (encodedLength < 1 || encodedLength > 16 * 1024 * 1024) throw new InvalidDataException("兼容显示帧长度无效");
                if (encoded == null || encoded.Length != encodedLength) encoded = new byte[encodedLength];
                await ReadExactly(stream, encoded, stopping.Token);
                pixels = DecodeOpaqueBgra(encoded, width, height, pixels);
                stopping.Token.ThrowIfCancellationRequested();
                var frame = new Frame(width, height, pixels);
                Interlocked.Increment(ref received);
                Interlocked.Exchange(ref pending, frame);
                // No queue grows during a slow presentation or GPU readback.
                await frame.Completion.Task.WaitAsync(stopping.Token);
                await stream.WriteAsync(new byte[] { 1 }, stopping.Token);
            }
        } catch (OperationCanceledException) when (stopping.IsCancellationRequested) { }
        catch (Exception ex) when (stopping.IsCancellationRequested && ex is IOException or SocketException or ObjectDisposedException) { }
        catch (Exception ex) { Volatile.Write(ref failure, ex.Message); }
    }

    static byte[] DecodeOpaqueBgra(byte[] encoded, int width, int height, byte[]? pixels)
    {
        using var memory = new MemoryStream(encoded, false);
        using var bitmap = new Bitmap(memory);
        if (bitmap.Width != width || bitmap.Height != height) throw new InvalidDataException("兼容显示帧尺寸不一致");
        int length = checked(width * height * 4);
        if (pixels == null || pixels.Length != length) pixels = new byte[length];
        var locked = bitmap.LockBits(new Rectangle(0, 0, width, height), ImageLockMode.ReadOnly, PixelFormat.Format32bppArgb);
        try {
            for (int y = 0; y < height; y++) Marshal.Copy(locked.Scan0 + y * locked.Stride, pixels, y * width * 4, width * 4);
        } finally { bitmap.UnlockBits(locked); }
        var words = MemoryMarshal.Cast<byte, uint>(pixels);
        for (int i = 0; i < words.Length; i++) words[i] |= 0xFF000000u;
        return pixels;
    }

    static async Task ReadExactly(NetworkStream stream, byte[] bytes, CancellationToken cancellation)
    {
        int offset = 0;
        while (offset < bytes.Length) {
            int count = await stream.ReadAsync(bytes.AsMemory(offset), cancellation);
            if (count == 0) throw new EndOfStreamException("兼容显示连接已关闭");
            offset += count;
        }
    }

    void PresentPending()
    {
        var frame = Interlocked.Exchange(ref pending, null);
        if (frame == null) return;
        try {
            if (source == null || source.Width != frame.Width || source.Height != frame.Height) {
                source?.Dispose(); source = new Dib(frame.Width, frame.Height);
            }
            Marshal.Copy(frame.Pixels, 0, source.Bits, frame.Pixels.Length);
            Dib output = source;
            if (frame.Width != bounds.Width || frame.Height != bounds.Height) {
                if (surface == null || surface.Width != bounds.Width || surface.Height != bounds.Height) {
                    surface?.Dispose(); surface = new Dib(bounds.Width, bounds.Height);
                }
                if (!Gdi.StretchBlt(surface.Dc, 0, 0, bounds.Width, bounds.Height, source.Dc, 0, 0,
                    frame.Width, frame.Height, 0x00CC0020)) throw new InvalidOperationException("兼容显示帧缩放失败");
                output = surface;
            }
            var origin = new Native.POINT();
            var size = new Gdi.SIZE { cx = bounds.Width, cy = bounds.Height };
            var blend = new Gdi.BLEND { Alpha = 255, Format = 1 };
            Marshal.SetLastPInvokeError(0);
            // SetWindowPos already placed this CHILD in parent-client coordinates.
            // A null destination preserves that position across ULW updates.
            bool ok = Gdi.UpdateLayeredWindow(Handle, IntPtr.Zero, IntPtr.Zero, ref size,
                output.Dc, ref origin, 0, ref blend, 2);
            lastError = ok ? 0 : Marshal.GetLastWin32Error();
            if (!ok) throw new InvalidOperationException("兼容显示帧呈现失败：" + lastError);
            if (Presented == 0) Native.ShowWindow(Handle, 4); // SW_SHOWNOACTIVATE
            Interlocked.Increment(ref presented);
            frame.Completion.TrySetResult();
        } catch (Exception ex) {
            Volatile.Write(ref failure, ex.Message);
            frame.Completion.TrySetException(ex);
        }
    }

    public void Dispose()
    {
        timer.Stop(); timer.Dispose();
        stopping.Cancel(); listener.Stop(); client?.Dispose();
        Interlocked.Exchange(ref pending, null)?.Completion.TrySetCanceled();
        source?.Dispose(); surface?.Dispose(); DestroyHandle();
        // Receive owns no GDI/window objects; cancellation never blocks the UI.
        _ = receiver.ContinueWith(_ => stopping.Dispose(), TaskScheduler.Default);
    }

    sealed record Frame(int Width, int Height, byte[] Pixels)
    {
        public TaskCompletionSource Completion { get; } = new(TaskCreationOptions.RunContinuationsAsynchronously);
    }

    sealed class Dib : IDisposable
    {
        public readonly int Width, Height;
        public readonly IntPtr Dc, Bits;
        readonly IntPtr bitmap, previous;
        public Dib(int width, int height)
        {
            Width = width; Height = height;
            Dc = Gdi.CreateCompatibleDC(IntPtr.Zero);
            var info = new Gdi.INFO { Size = 40, Width = width, Height = -height, Planes = 1, Bits = 32 };
            bitmap = Gdi.CreateDIBSection(Dc, ref info, 0, out Bits, IntPtr.Zero, 0);
            if (Dc == IntPtr.Zero || bitmap == IntPtr.Zero) {
                if (Dc != IntPtr.Zero) Gdi.DeleteDC(Dc);
                throw new InvalidOperationException("兼容显示帧缓冲创建失败");
            }
            previous = Gdi.SelectObject(Dc, bitmap);
        }
        public void Dispose() { Gdi.SelectObject(Dc, previous); Gdi.DeleteObject(bitmap); Gdi.DeleteDC(Dc); }
    }

    internal static class Gdi
    {
        [StructLayout(LayoutKind.Sequential)] public struct SIZE { public int cx, cy; }
        [StructLayout(LayoutKind.Sequential, Pack = 1)] public struct BLEND { public byte Op, Flags, Alpha, Format; }
        [StructLayout(LayoutKind.Sequential)] public struct INFO {
            public uint Size; public int Width, Height; public ushort Planes, Bits;
            public uint Compression, ImageSize; public int XPels, YPels; public uint Used, Important, Color;
        }
        [DllImport("gdi32.dll")] public static extern IntPtr CreateCompatibleDC(IntPtr dc);
        [DllImport("gdi32.dll")] public static extern IntPtr CreateDIBSection(IntPtr dc, ref INFO info, uint usage, out IntPtr bits, IntPtr section, uint offset);
        [DllImport("gdi32.dll")] public static extern IntPtr SelectObject(IntPtr dc, IntPtr obj);
        [DllImport("gdi32.dll")] public static extern bool DeleteObject(IntPtr obj);
        [DllImport("gdi32.dll")] public static extern bool DeleteDC(IntPtr dc);
        [DllImport("gdi32.dll")] public static extern bool StretchBlt(IntPtr dst, int x, int y, int w, int h, IntPtr src, int sx, int sy, int sw, int sh, uint rop);
        [DllImport("user32.dll", SetLastError = true)] public static extern bool UpdateLayeredWindow(IntPtr hwnd, IntPtr dstDc, IntPtr position, ref SIZE size,
            IntPtr srcDc, ref Native.POINT origin, uint key, ref BLEND blend, uint flags);
        [DllImport("user32.dll")] public static extern IntPtr GetDC(IntPtr hwnd);
        [DllImport("user32.dll")] public static extern int ReleaseDC(IntPtr hwnd, IntPtr dc);
        [DllImport("gdi32.dll")] public static extern uint GetPixel(IntPtr dc, int x, int y);
    }
}
