using Avalonia;
using Avalonia.Controls;
using Avalonia.Controls.Documents;
using Avalonia.Layout;
using Avalonia.Media;
using Avalonia.Threading;

namespace TorrMoz.App.Ui;

/// <summary>Line icons on a 24-unit grid, drawn in the inherited or given color.</summary>
public sealed class Glyph : Control
{
    public static readonly StyledProperty<IBrush?> BrushProperty = AvaloniaProperty.Register<Glyph, IBrush?>(nameof(Brush));
    public static readonly StyledProperty<string> KindProperty = AvaloniaProperty.Register<Glyph, string>(nameof(Kind), "");

    private static readonly Dictionary<string, string> Shapes = new()
    {
        ["pause"] = "M9,6 L9,18 M15,6 L15,18",
        ["play"] = "M8,5 L19,12 L8,19 Z",
        ["retry"] = "M19,12 A7,7 0 1 1 16.5,6.6 M17,3 L17,7.5 L12.500,7.500",
        ["folder"] = "M3,7 L3,18 L21,18 L21,9 L12,9 L10,6 L3,6 Z",
        ["trash"] = "M4,7 L20,7 M9,7 L9,4 L15,4 L15,7 M6,7 L7,20 L17,20 L18,7",
        ["plus"] = "M12,5 L12,19 M5,12 L19,12",
        ["gear"] = "M10.08,4.85 L10.44,2.12 L13.56,2.12 L13.92,4.85 L15.70,5.59 L17.88,3.91 L20.09,6.12 L18.41,8.30 L19.15,10.08 L21.88,10.44 L21.88,13.56 L19.15,13.92 L18.41,15.70 L20.09,17.88 L17.88,20.09 L15.70,18.41 L13.92,19.15 L13.56,21.88 L10.44,21.88 L10.08,19.15 L8.30,18.41 L6.12,20.09 L3.91,17.88 L5.59,15.70 L4.85,13.92 L2.12,13.56 L2.12,10.44 L4.85,10.08 L5.59,8.30 L3.91,6.12 L6.12,3.91 L8.30,5.59 Z M15.2,12 A3.2,3.2 0 1 1 8.8,12 A3.2,3.2 0 1 1 15.2,12 Z",
        ["gauge"] = "M4,18 A9,9 0 1 1 20,18 M12,14 L8,9",
        ["disc"] = "M12,3 A9,9 0 1 1 11.99,3 Z M12,10 A2,2 0 1 1 11.99,10 Z",
        ["video"] = "M3,5 L21,5 L21,19 L3,19 Z M10,9 L15,12 L10,15 Z",
        ["archive"] = "M3,4 L21,4 L21,8 L3,8 Z M5,8 L5,20 L19,20 L19,8 M10,12 L14,12",
        ["link"] = "M10,14 L14,10 M9,8 L11.500,5.500 A4.500,4.500 0 0 1 18.500,12.500 L16,15 M15,16 L12.500,18.500 A4.500,4.500 0 0 1 5.500,11.500 L8,9",
        ["download"] = "M12,3 L12,16 M7,11 L12,16 L17,11 M5,21 L19,21",
        ["right"] = "M9,5 L16,12 L9,19",
        ["down"] = "M5,9 L12,16 L19,9",
    };

    static Glyph() => AffectsRender<Glyph>(BrushProperty, KindProperty, TextElement.ForegroundProperty);

    public Glyph(string kind, double size = 16)
    {
        Kind = kind;
        Width = Height = size;
        IsHitTestVisible = false;
    }

    public IBrush? Brush { get => GetValue(BrushProperty); set => SetValue(BrushProperty, value); }
    public string Kind { get => GetValue(KindProperty); set => SetValue(KindProperty, value); }

    public override void Render(DrawingContext context)
    {
        if (!Shapes.TryGetValue(Kind, out var data)) return;
        var brush = Brush ?? GetValue(TextElement.ForegroundProperty);
        using (context.PushTransform(Matrix.CreateScale(Bounds.Width / 24, Bounds.Height / 24)))
            context.DrawGeometry(null, new Pen(brush, 1.8, lineCap: PenLineCap.Round, lineJoin: PenLineJoin.Round), Geometry.Parse(data));
    }
}

/// <summary>Ring progress. Spinning = unknown size (magnet without a file list).</summary>
public sealed class ProgressRing : Control
{
    public static readonly StyledProperty<IBrush?> ColorProperty = AvaloniaProperty.Register<ProgressRing, IBrush?>(nameof(Color));
    public static readonly StyledProperty<IBrush?> TrackProperty = AvaloniaProperty.Register<ProgressRing, IBrush?>(nameof(Track));

    private DispatcherTimer? _timer;
    private double _fraction, _angle;
    private bool _spinning;

    static ProgressRing() => AffectsRender<ProgressRing>(ColorProperty, TrackProperty);

    public IBrush? Color { get => GetValue(ColorProperty); set => SetValue(ColorProperty, value); }
    public IBrush? Track { get => GetValue(TrackProperty); set => SetValue(TrackProperty, value); }

    public void Show(double fraction, bool spinning)
    {
        (_fraction, _spinning) = (fraction, spinning);
        UpdateTimer();
        InvalidateVisual();
    }

    protected override void OnAttachedToVisualTree(VisualTreeAttachmentEventArgs e)
    {
        base.OnAttachedToVisualTree(e);
        UpdateTimer();
    }

    protected override void OnDetachedFromVisualTree(VisualTreeAttachmentEventArgs e)
    {
        base.OnDetachedFromVisualTree(e);
        _timer?.Stop();
    }

    private void UpdateTimer()
    {
        if (!_spinning) { _timer?.Stop(); return; }
        _timer ??= new DispatcherTimer(TimeSpan.FromMilliseconds(50), DispatcherPriority.Background, (_, _) =>
        {
            _angle = (_angle + 11) % 360;
            InvalidateVisual();
        });
        _timer.Start();
    }

    public override void Render(DrawingContext context)
    {
        const double line = 3;
        var center = new Point(Bounds.Width / 2, Bounds.Height / 2);
        var radius = Math.Min(Bounds.Width, Bounds.Height) / 2 - line / 2;
        context.DrawEllipse(null, new Pen(Track, line), center, radius, radius);
        var sweep = _spinning ? 260 : 360 * Math.Clamp(_fraction, 0.001, 1);
        var pen = new Pen(Color, line, lineCap: PenLineCap.Round);
        if (sweep >= 359.9)
        {
            context.DrawEllipse(null, pen, center, radius, radius);
            return;
        }
        var start = (_spinning ? _angle : 0) - 90;
        Point At(double degrees) => center + new Vector(Math.Cos(degrees * Math.PI / 180), Math.Sin(degrees * Math.PI / 180)) * radius;
        var geometry = new StreamGeometry();
        using (var path = geometry.Open())
        {
            path.BeginFigure(At(start), false);
            path.ArcTo(At(start + sweep), new Size(radius, radius), 0, sweep > 180, SweepDirection.Clockwise);
            path.EndFigure(false);
        }
        context.DrawGeometry(null, pen, geometry);
    }
}

/// <summary>Last minute of download speed.</summary>
public sealed class Sparkline : Control
{
    public static readonly StyledProperty<IBrush?> ColorProperty = AvaloniaProperty.Register<Sparkline, IBrush?>(nameof(Color));
    private double[] _values = [];

    static Sparkline() => AffectsRender<Sparkline>(ColorProperty);

    public IBrush? Color { get => GetValue(ColorProperty); set => SetValue(ColorProperty, value); }

    public void Show(double[] values)
    {
        _values = values;
        InvalidateVisual();
    }

    public override void Render(DrawingContext context)
    {
        if (_values.Length < 2) return;
        var peak = Math.Max(_values.Max(), 1_000_000) * 1.15;
        var points = _values.Select((v, i) => new Point(
            4 + (double)i / (_values.Length - 1) * (Bounds.Width - 8),
            Bounds.Height - 4 - v / peak * (Bounds.Height - 8))).ToArray();
        var pen = new Pen(Color, 2, lineCap: PenLineCap.Round, lineJoin: PenLineJoin.Round);
        var geometry = new StreamGeometry();
        using (var path = geometry.Open())
        {
            path.BeginFigure(points[0], false);
            foreach (var point in points.Skip(1)) path.LineTo(point);
            path.EndFigure(false);
        }
        context.DrawGeometry(null, pen, geometry);
        context.DrawEllipse(Color, null, points[^1], 3.5, 3.5);
    }
}

/// <summary>Small factories so the views read as layout.</summary>
public static class Ui
{
    public static TextBlock Text(string text = "", double size = 13, FontWeight weight = FontWeight.Normal, string color = "text")
    {
        var block = new TextBlock
        {
            Text = text, FontSize = size, FontWeight = weight,
            VerticalAlignment = VerticalAlignment.Center, TextWrapping = TextWrapping.NoWrap,
        };
        return block.Paint(TextBlock.ForegroundProperty, color);
    }

    public static TextBlock Wrapped(string text, double size = 12, string color = "sub")
    {
        var block = Text(text, size, FontWeight.Normal, color);
        block.TextWrapping = TextWrapping.Wrap;
        return block;
    }

    public static Button IconButton(string icon, string tip, Action click)
    {
        var button = new Button
        {
            Content = new Glyph(icon), Width = 32, Height = 32, Padding = default,
            Background = Brushes.Transparent, BorderThickness = default, CornerRadius = new CornerRadius(16),
            HorizontalContentAlignment = HorizontalAlignment.Center, VerticalContentAlignment = VerticalAlignment.Center,
            Focusable = false,
        };
        button.Classes.Add("flat");
        ToolTip.SetTip(button, tip);
        Avalonia.Automation.AutomationProperties.SetName(button, tip);
        button.Click += (_, _) => click();
        return button;
    }

    public static Button Button(string text, Action click, bool primary = false)
    {
        var button = new Button { Content = text, MinWidth = 96, HorizontalContentAlignment = HorizontalAlignment.Center };
        if (primary) button.Classes.Add("accent");
        button.Click += (_, _) => click();
        return button;
    }

    public static StackPanel Row(double spacing, params Control[] children)
    {
        var panel = new StackPanel { Orientation = Orientation.Horizontal, Spacing = spacing };
        panel.Children.AddRange(children);
        return panel;
    }

    public static StackPanel Column(double spacing, params Control[] children)
    {
        var panel = new StackPanel { Spacing = spacing };
        panel.Children.AddRange(children);
        return panel;
    }

    public static T Dock<T>(this T control, Dock dock) where T : Control
    {
        DockPanel.SetDock(control, dock);
        return control;
    }

    public static T Column<T>(this T control, int column) where T : Control
    {
        Grid.SetColumn(control, column);
        return control;
    }
}
