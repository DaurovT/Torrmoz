using Avalonia;
using Avalonia.Controls;
using Avalonia.Media;
using Avalonia.Media.Imaging;
using TorrMoz.Core;

namespace TorrMoz.App.Ui;

/// <summary>Tray icon with three states (idle, downloading, all paused) and a short menu.</summary>
public sealed class Tray : IDisposable
{
    private readonly AppModel _model;
    private readonly TrayIcon _icon = new() { ToolTipText = "TorrMoz" };
    private readonly Action _open, _add, _quit;
    private string _iconKey = "", _menuKey = "";

    public Tray(AppModel model, Action open, Action add, Action quit)
    {
        (_model, _open, _add, _quit) = (model, open, add, quit);
        _icon.Clicked += (_, _) => _open();
        // The system icon is only created once it is registered with the application.
        TrayIcon.SetIcons(Application.Current!, [_icon]);
        _model.Changed += Update;
        Update();
    }

    public void Dispose()
    {
        _model.Changed -= Update;
        _icon.Dispose();
    }

    private void Update()
    {
        _icon.IsVisible = _model.Settings.ShowTrayIcon;
        var downloading = _model.DownloadingCount > 0;
        var paused = !downloading && !_model.HasRunning && _model.Items.Any(i => i.Status == ItemStatus.Paused);
        var percent = downloading ? (int)(_model.OverallProgress * 50) * 2 : -1;

        var iconKey = $"{percent}/{paused}/{_model.Settings.Accent}";
        if (iconKey != _iconKey)
        {
            _iconKey = iconKey;
            _icon.Icon = Draw(Palette.Rgb(Palette.AccentColors(_model.Settings.Accent).Light), percent, paused);
        }
        _icon.ToolTipText = downloading
            ? $"TorrMoz  {Format.Percent(_model.OverallProgress)}  ↓ {Format.Speed(_model.TotalDown)}"
            : "TorrMoz";

        var active = _model.Items.Where(i => !i.IsComplete).Take(5).Select(i => $"{Short(i.Name)} — {i.Label}").ToList();
        // Rebuilding the menu while it is open would close it, so only do it on real changes.
        var menuKey = $"{string.Join('|', active)}/{_model.HasRunning}/{_model.Settings.LimitEnabled}/{_model.Items.Count > 0}";
        if (menuKey == _menuKey) return;
        _menuKey = menuKey;

        var menu = new NativeMenu();
        void Add(string title, Action action, bool enabled = true)
        {
            var item = new NativeMenuItem(title) { IsEnabled = enabled };
            item.Click += (_, _) => action();
            menu.Items.Add(item);
        }
        foreach (var line in active) Add(line, _open);
        if (active.Count > 0) menu.Items.Add(new NativeMenuItemSeparator());
        Add(_model.HasRunning ? L.T("Пауза всех") : L.T("Продолжить все"), _model.PauseOrResumeAll, _model.Items.Count > 0);
        Add((_model.Settings.LimitEnabled ? "✓ " : "") + L.T("Лимит скорости"), _model.ToggleLimit);
        menu.Items.Add(new NativeMenuItemSeparator());
        Add(L.T("Открыть TorrMoz"), _open);
        Add(L.T("Добавить торрент…"), _add);
        menu.Items.Add(new NativeMenuItemSeparator());
        Add(L.T("Завершить TorrMoz"), _quit);
        _icon.Menu = menu;
    }

    private static string Short(string name) => name.Length > 40 ? name[..39] + "…" : name;

    /// <summary>32 px icon drawn from the logo geometry: white mark on an accent disc.</summary>
    private static WindowIcon Draw(Color accent, int percent, bool paused)
    {
        using var bitmap = new RenderTargetBitmap(new PixelSize(32, 32));
        using (var context = bitmap.CreateDrawingContext())
        {
            context.DrawEllipse(new SolidColorBrush(accent), null, new Point(16, 16), 16, 16);
            var pen = new Pen(Brushes.White, 3, lineCap: PenLineCap.Round, lineJoin: PenLineJoin.Round);
            if (paused)
            {
                context.DrawLine(pen, new Point(12.5, 10), new Point(12.5, 22));
                context.DrawLine(pen, new Point(19.5, 10), new Point(19.5, 22));
            }
            else
            {
                context.DrawGeometry(null, pen, Geometry.Parse("M16,8 L16,22 M10,17 L16,23 L22,17"));
                if (percent >= 0)
                    context.DrawRectangle(Brushes.White, null, new Rect(5, 26, 22 * Math.Max(percent, 4) / 100.0, 3));
            }
        }
        using var stream = new MemoryStream();
        bitmap.Save(stream);
        stream.Position = 0;
        return new WindowIcon(stream);
    }
}
