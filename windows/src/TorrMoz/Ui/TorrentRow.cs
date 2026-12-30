using Avalonia;
using Avalonia.Controls;
using Avalonia.Layout;
using Avalonia.Media;
using TorrMoz.Core;

namespace TorrMoz.App.Ui;

/// <summary>One row of the list. Updated in place once a second so selection and hover stay put.</summary>
public sealed class TorrentRow : ListBoxItem
{
    protected override Type StyleKeyOverride => typeof(ListBoxItem);

    public int Id { get; }
    private readonly ProgressRing _ring = new() { Width = 40, Height = 40 };
    private readonly Glyph _kind = new("archive", 17);
    private readonly TextBlock _name = Ui.Text(weight: FontWeight.Medium);
    private readonly TextBlock _detail = Ui.Text(size: 12, color: "sub");
    private readonly TextBlock _label = Ui.Text(size: 11, weight: FontWeight.SemiBold);
    private readonly Border _badge;
    private readonly Button _primary;
    private PrimaryAction? _action;
    private ItemStatus? _status;

    public TorrentRow(int id, Action<int> primary, Action<int> reveal)
    {
        Id = id;
        Padding = new Thickness(14, 8);
        HorizontalContentAlignment = HorizontalAlignment.Stretch;

        _ring.Paint(ProgressRing.TrackProperty, "track");
        _kind.Paint(Glyph.BrushProperty, "text");
        _name.TextTrimming = TextTrimming.CharacterEllipsis;
        _detail.TextTrimming = TextTrimming.CharacterEllipsis;
        _badge = new Border
        {
            Child = _label, Height = 22, Padding = new Thickness(9, 0), CornerRadius = new CornerRadius(11),
            VerticalAlignment = VerticalAlignment.Center,
        }.Paint(Border.BackgroundProperty, "track");
        _primary = Ui.IconButton("pause", "", () => primary(Id));
        var folder = Ui.IconButton("folder", L.T("Показать в папке"), () => reveal(Id));

        var grid = new Grid { ColumnDefinitions = new ColumnDefinitions("Auto,*,Auto,Auto,Auto"), ColumnSpacing = 12 };
        grid.Children.Add(new Panel { Children = { _ring, _kind } }.Column(0));
        var text = Ui.Column(3, _name, _detail).Column(1);
        text.VerticalAlignment = VerticalAlignment.Center;
        grid.Children.Add(text);
        grid.Children.Add(_badge.Column(2));
        grid.Children.Add(_primary.Column(3));
        grid.Children.Add(folder.Column(4));
        Content = grid;
    }

    public void Update(TorrentItem item, bool highlighted)
    {
        _name.Text = item.Name;
        _detail.Text = item.Detail;
        _label.Text = item.Label;
        ToolTip.SetTip(_name, item.Name);
        _ring.Show(item.Ring, item.Status == ItemStatus.Metadata);
        _kind.Kind = item.Kind switch { ItemKind.Disc => "disc", ItemKind.Video => "video", _ => "archive" };
        Avalonia.Automation.AutomationProperties.SetName(this, $"{item.Name}, {item.Label}, {item.Detail}");

        if (highlighted) this.Paint(BackgroundProperty, "accentSoft");
        else ClearValue(BackgroundProperty);

        if (_status != item.Status)
        {
            _status = item.Status;
            var (ring, label) = item.Status switch
            {
                ItemStatus.Checking => ("amberRing", "amberText"),
                ItemStatus.Paused => ("gray", "sub"),
                ItemStatus.Seeding or ItemStatus.Done => ("green", "green"),
                ItemStatus.Error => ("red", "red"),
                _ => ("accent", "accent"),
            };
            _ring.Paint(ProgressRing.ColorProperty, ring);
            _label.Paint(TextBlock.ForegroundProperty, label);
            _detail.Paint(TextBlock.ForegroundProperty, item.Status == ItemStatus.Error ? "red" : "sub");
        }
        if (_action != item.Action)
        {
            _action = item.Action;
            var (icon, tip) = item.Action switch
            {
                PrimaryAction.Pause => ("pause", L.T("Пауза")),
                PrimaryAction.Resume => ("play", L.T("Продолжить")),
                _ => ("retry", L.T("Повторить")),
            };
            ((Glyph)_primary.Content!).Kind = icon;
            ToolTip.SetTip(_primary, tip);
            Avalonia.Automation.AutomationProperties.SetName(_primary, tip);
        }
    }
}
