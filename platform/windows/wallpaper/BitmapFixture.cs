using System.Drawing;
using System.Text.Json;
using System.Windows.Forms;

// An owned visible test parent verifies REAL desktop pixels, not a GPU
// viewport or style flags. It never changes the Explorer desktop hierarchy.
internal static class BitmapFixture
{
    public static void Run(string folder)
    {
        Directory.CreateDirectory(folder);
        using var parent = new Form { Text = "Moyu bitmap presentation test", StartPosition = FormStartPosition.Manual,
            Location = new Point(160, 180), ClientSize = new Size(320, 180), FormBorderStyle = FormBorderStyle.FixedToolWindow,
            BackColor = Color.Blue, TopMost = true, ShowInTaskbar = false };
        BitmapPresenter? presenter = null;
        using var tick = new System.Windows.Forms.Timer { Interval = 50 };
        long started = Environment.TickCount64;
        int matching = 0;
        uint actual = 0;
        parent.Shown += (_, _) => {
            var origin = parent.PointToScreen(Point.Empty);
            presenter = new BitmapPresenter(parent.Handle, new Rectangle(origin, parent.ClientSize), IntPtr.Zero);
            File.WriteAllText(Path.Combine(folder, "endpoint.json"), JsonSerializer.Serialize(presenter.Endpoint));
            tick.Start();
        };
        tick.Tick += (_, _) => {
            if (presenter == null) return;
            if (presenter.Presented > 0) {
                var p = parent.PointToScreen(new Point(80, 60));
                var dc = BitmapPresenter.Gdi.GetDC(IntPtr.Zero);
                try { actual = BitmapPresenter.Gdi.GetPixel(dc, p.X, p.Y); }
                finally { BitmapPresenter.Gdi.ReleaseDC(IntPtr.Zero, dc); }
                // Test sender renders pure red at this point: COLORREF=0xFF.
                if ((actual & 255) >= 250 && ((actual >> 8) & 255) <= 3 && ((actual >> 16) & 255) <= 3) matching++;
            }
            if (matching >= 3 || presenter.Failure != "" || Environment.TickCount64 - started > 12000) {
                bool passed = matching >= 3 && presenter.Failure == "";
                File.WriteAllText(Path.Combine(folder, "bitmap-check.json"), JsonSerializer.Serialize(new {
                    bridge_version = Program.BridgeVersion, passed, screen_pixel_colorref = actual,
                    matching_screen_samples = matching, presenter = presenter.Diagnostics,
                    pixel_evidence = presenter.PixelEvidence(), foreground_class = Native.Class(Native.GetForegroundWindow()) }, Native.JsonOptions));
                Environment.ExitCode = passed ? 0 : 1;
                tick.Stop(); presenter.Dispose(); presenter = null; parent.Close();
            }
        };
        try { Application.Run(parent); }
        finally { presenter?.Dispose(); }
    }
}
