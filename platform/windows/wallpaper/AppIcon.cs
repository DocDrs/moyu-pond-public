using System.Drawing;
using System.Reflection;
using System.Security.Cryptography;
using System.Text.Json;
using System.Windows.Forms;

// The tray owns a copy of the embedded project mark, independent of the EXE path.
internal static class AppIcon
{
    internal static Icon Create()
    {
        using var stream = Assembly.GetExecutingAssembly().GetManifestResourceStream("MoyuPond.App.ico")
            ?? throw new InvalidOperationException("Embedded Moyu Pond icon is missing");
        using var source = new Icon(stream, SystemInformation.SmallIconSize);
        return (Icon)source.Clone();
    }

    // Hidden component only: never add a notification icon, attach a window or open a save.
    internal static void SelfTest(string destination)
    {
        using var stream = Assembly.GetExecutingAssembly().GetManifestResourceStream("MoyuPond.App.ico")
            ?? throw new InvalidOperationException("Embedded Moyu Pond icon is missing");
        using var bytes = new MemoryStream();
        stream.CopyTo(bytes);
        using var icon = Create();
        using var tray = new NotifyIcon { Icon = icon, Visible = false };
        using var bitmap = tray.Icon.ToBitmap();
        int red = 0, dark = 0, transparent = 0;
        for (int y = 0; y < bitmap.Height; y++)
        for (int x = 0; x < bitmap.Width; x++) {
            var c = bitmap.GetPixel(x, y);
            if (c.A < 16) transparent++;
            else if (c.R > 120 && c.R > c.G * 1.4 && c.R > c.B * 1.4) red++;
            else if (c.R < 60 && c.G < 70 && c.B < 80) dark++;
        }
        if (tray.Icon.Handle == IntPtr.Zero || tray.Visible || red == 0 || dark == 0 || transparent == 0)
            throw new InvalidOperationException("Tray did not receive the project fish icon");
        File.WriteAllText(destination, JsonSerializer.Serialize(new {
            embedded_sha256 = Convert.ToHexString(SHA256.HashData(bytes.ToArray())).ToLowerInvariant(),
            width = bitmap.Width, height = bitmap.Height, red_pixels = red, dark_pixels = dark,
            transparent_pixels = transparent, tray_visible = tray.Visible, project_icon = true
        }));
    }
}
