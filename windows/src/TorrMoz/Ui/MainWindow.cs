using Avalonia;
using Avalonia.Controls;
using Avalonia.Controls.Primitives;
using Avalonia.Controls.Shapes;
using Avalonia.Controls.Templates;
using Avalonia.Input;
using Avalonia.Input.Platform;
using Avalonia.Interactivity;
using Avalonia.Layout;
using Avalonia.Media;
using Avalonia.Platform.Storage;
using TorrMoz.App.System;
using TorrMoz.Core;

namespace TorrMoz.App.Ui;

/// <summary>The one window: toolbar, speed, list, footer.</summary>
public sealed class MainWindow : Window
{
    private readonly AppModel _model;
    private readonly Action _showSettings;

    private readonly ToggleButton[] _filters;
    private readonly Button _limit = new() { CornerRadius = new CornerRadius(16), Height = 32, Focusable = false };
    private readonly TextBlock _limitText = Ui.Text(size: 12, weight: FontWeight.Medium);
    private readonly Button _remove;
    private readonly TextBlock _down = Ui.Text(size: 34, weight: FontWeight.SemiBold);
    private readonly TextBlock _downUnit = Ui.Text(size: 14, color: "sub");
    private readonly TextBlock _up = Ui.Text(size: 17, weight: FontWeight.Medium);
    private readonly Sparkline _spark = new() { Height = 48, MaxWidth = 280 };
    private readonly ListBox _list = new() { SelectionMode = SelectionMode.Multiple, Background = Brushes.Transparent };
    private readonly TextBlock _nothing = Ui.Text(color: "sub");
    private readonly TextBlock _footer = Ui.Text(size: 11, color: "sub");
    private readonly Control _content;
    private readonly Control _empty;
    private readonly TextBlock _emptyTitle = Ui.Text(size: 17, weight: FontWeight.SemiBold);
    private readonly Border _dropOverlay;
    private readonly Border _banner;
    private readonly Dictionary<int, TorrentRow> _rows = [];
    private readonly Dictionary<Category, ListBoxItem> _headers = [];
    private int? _scrolledTo;
    private bool _syncing;

    public MainWindow(AppModel model, Action showSettings)
    {
        _model = model;
        _showSettings = showSettings;
        Title = "TorrMoz";
        Width = 1000;
        Height = 640;
        MinWidth = 720;
        MinHeight = 420;
        WindowStartupLocation = WindowStartupLocation.CenterScreen;
        this.Paint(BackgroundProperty, "window");

        // Toolbar
        _filters = new[] { L.T("Все"), L.T("Активные"), L.T("Готовые") }.Select((_, index) =>
        {
            var button = new ToggleButton { Focusable = false, Height = 32, Padding = new Thickness(12, 0), CornerRadius = new CornerRadius(8) };
            button.Classes.Add("filter");
            button.Click += (_, _) => _model.SetFilter((Filter)index);
            return button;
        }).ToArray();
        _limit.Content = Ui.Row(7, new Glyph("gauge"), _limitText);
        _limit.Click += (_, _) => _model.ToggleLimit();
        ToolTip.SetTip(_limit, L.T("Ограничить скорость (Ctrl+T)"));
        _remove = Ui.IconButton("trash", L.T("Удалить из списка (Delete). С файлами — Shift+Delete"), () => Remove(false));
        var add = Ui.IconButton("plus", L.T("Открыть .torrent (Ctrl+O) или вставить magnet-ссылку (Ctrl+V)"), ChooseFiles);
        var gear = Ui.IconButton("gear", L.T("Настройки (Ctrl+,)"), () => _showSettings());
        var right = Ui.Row(6, _limit, _remove, add, gear).Dock(Avalonia.Controls.Dock.Right);
        var toolbar = new Border
        {
            Padding = new Thickness(14, 9),
            Child = new DockPanel { LastChildFill = false, Children = { right, Ui.Row(4, _filters).Dock(Avalonia.Controls.Dock.Left) } },
        }.Paint(Border.BackgroundProperty, "chrome");

        // Speed
        _spark.Paint(Sparkline.ColorProperty, "accent");
        ToolTip.SetTip(_spark, L.T("График скорости за последнюю минуту"));
        static TextBlock Caption(string text) => Ui.Text(text.ToUpper(L.Culture), 11, FontWeight.SemiBold, "sub");
        var downRow = Ui.Row(6, _down, _downUnit);
        _downUnit.VerticalAlignment = VerticalAlignment.Bottom;
        _downUnit.Margin = new Thickness(0, 0, 0, 7);
        var up = Ui.Column(2, Caption(L.T("Отдача")), _up);
        up.VerticalAlignment = VerticalAlignment.Bottom;
        up.Margin = new Thickness(0, 0, 0, 4);
        var speedGrid = new Grid { ColumnDefinitions = new ColumnDefinitions("Auto,Auto,*"), ColumnSpacing = 24 };
        speedGrid.Children.Add(Ui.Column(2, Caption(L.T("Загрузка")), downRow).Column(0));
        speedGrid.Children.Add(up.Column(1));
        _spark.HorizontalAlignment = HorizontalAlignment.Stretch;
        speedGrid.Children.Add(_spark.Column(2));
        var speed = new Border { Padding = new Thickness(24, 12, 24, 16), BorderThickness = new Thickness(0, 0, 0, 1), Child = speedGrid }
            .Paint(Border.BackgroundProperty, "chrome").Paint(Border.BorderBrushProperty, "border");

        // List and footer
        // Rows are ready-made controls that move between positions; a virtualizing panel
        // leaves moved ones blank.
        _list.ItemsPanel = new FuncTemplate<Panel?>(() => new StackPanel());
        _list.SelectionChanged += (_, _) =>
        {
            if (_syncing) return;
            _model.Selection.Clear();
            _model.Selection.UnionWith(_list.SelectedItems!.OfType<TorrentRow>().Select(r => r.Id));
            _remove.IsEnabled = _model.Selection.Count > 0;
        };
        _list.DoubleTapped += (_, e) => { if (Selected.Count > 0) Reveal(Selected); };
        _list.ContextMenu = new ContextMenu();
        _list.ContextMenu.Opening += (_, e) => { if (!FillMenu(_list.ContextMenu)) e.Cancel = true; };
        _nothing.HorizontalAlignment = HorizontalAlignment.Center;
        var footer = new Border { Padding = new Thickness(18, 7), BorderThickness = new Thickness(0, 1, 0, 0), Child = _footer }
            .Paint(Border.BorderBrushProperty, "border");
        _content = new DockPanel
        {
            Children =
            {
                speed.Dock(Avalonia.Controls.Dock.Top), footer.Dock(Avalonia.Controls.Dock.Bottom),
                new Panel { Children = { _list, _nothing } },
            },
        };

        _empty = EmptyState();
        _dropOverlay = DropOverlay();
        _banner = Banner();
        var root = new DockPanel
        {
            Children =
            {
                toolbar.Dock(Avalonia.Controls.Dock.Top), _banner.Dock(Avalonia.Controls.Dock.Top),
                new Panel { Children = { _empty, _content, _dropOverlay } },
            },
        };
        Content = root;

        DragDrop.SetAllowDrop(this, true);
        AddHandler(DragDrop.DragOverEvent, OnDragOver);
        AddHandler(DragDrop.DragLeaveEvent, (_, _) => Dragging(false));
        AddHandler(DragDrop.DropEvent, OnDrop);
        AddHandler(KeyDownEvent, OnKey, RoutingStrategies.Tunnel);

        _model.Changed += Render;
        Render();
    }

    private HashSet<int> Selected => _model.Selection;

    public void Render()
    {
        var empty = _model.Items.Count == 0;
        _empty.IsVisible = empty;
        _content.IsVisible = !empty;

        var names = new[] { L.T("Все"), L.T("Активные"), L.T("Готовые") };
        for (var i = 0; i < _filters.Length; i++)
        {
            _filters[i].Content = $"{names[i]} {_model.Count((Filter)i)}";
            _filters[i].IsChecked = (int)_model.Filter == i;
            _filters[i].IsEnabled = !empty;
        }

        var limited = _model.Settings.LimitEnabled;
        _limitText.Text = limited ? L.T("Лимит {0}", Format.Limit(_model.Settings.SpeedLimit.DownloadKBps)) : L.T("Без лимита");
        _limit.Classes.Set("accent", limited);
        _limitText.Paint(TextBlock.ForegroundProperty, limited ? "onAccent" : "text");

        var (number, unit) = Format.SpeedParts(_model.TotalDown);
        _down.Text = number;
        _downUnit.Text = unit;
        _up.Text = Format.Speed(_model.TotalUp);
        _spark.Show(_model.DownHistory);

        RenderList();
        _remove.IsEnabled = Selected.Count > 0;

        var parts = new List<string> { Plural.Torrents(_model.Items.Count), Plural.Downloading(_model.DownloadingCount) };
        if (_model.FreeSpace is { } free) parts.Add(L.T("свободно {0}", Format.Size(free)));
        _footer.Text = string.Join("  ·  ", parts);

        _banner.IsVisible = OperatingSystem.IsWindows() && !_model.Settings.AskedToBeDefaultApp && !(Associations.IsDefaultForMagnet && Associations.IsDefaultForFiles);
    }

    private void RenderList()
    {
        _syncing = true;
        var visible = _model.VisibleItems.ToList();
        var ids = visible.Select(i => i.Id).ToHashSet();
        foreach (var gone in _rows.Keys.Where(id => !ids.Contains(id)).ToList())
        {
            _list.Items.Remove(_rows[gone]);
            _rows.Remove(gone);
        }
        var grouped = _model.Settings.GroupByType;
        var shown = grouped ? visible.Select(i => i.Category).ToHashSet() : [];
        foreach (var gone in _headers.Keys.Where(c => !shown.Contains(c)).ToList())
        {
            _list.Items.Remove(_headers[gone]);
            _headers.Remove(gone);
        }
        var position = 0;
        void Place(ListBoxItem line)
        {
            if (position >= _list.Items.Count || !ReferenceEquals(_list.Items[position], line))
            {
                _list.Items.Remove(line);
                _list.Items.Insert(position, line);
            }
            position++;
        }
        Category? group = null;
        foreach (var item in visible)
        {
            if (grouped && item.Category != group)
            {
                group = item.Category;
                if (!_headers.TryGetValue(item.Category, out var header))
                    _headers[item.Category] = header = GroupHeader();
                ((TextBlock)header.Content!).Text = $"{Categories.Title(item.Category)}  {visible.Count(i => i.Category == item.Category)}";
                Place(header);
            }
            if (!_rows.TryGetValue(item.Id, out var row))
                _rows[item.Id] = row = new TorrentRow(item.Id, _model.Primary, id => Reveal([id]));
            row.Update(item, _model.Highlighted == item.Id);
            Place(row);
            var selected = Selected.Contains(item.Id);
            if (row.IsSelected != selected) row.IsSelected = selected;
        }
        _nothing.IsVisible = visible.Count == 0;
        _nothing.Text = _model.Filter == Filter.Done ? L.T("Готовых загрузок пока нет") : L.T("Активных загрузок нет");
        _syncing = false;

        if (_model.Highlighted != _scrolledTo)
        {
            _scrolledTo = _model.Highlighted;
            if (_scrolledTo is { } id && _rows.TryGetValue(id, out var row)) _list.ScrollIntoView(row);
        }
    }

    /// <summary>A group's title. Disabled, so it can't be selected and the arrows skip it.</summary>
    private static ListBoxItem GroupHeader() => new()
    {
        Content = Ui.Text(size: 11, weight: FontWeight.SemiBold, color: "sub"),
        Padding = new Thickness(18, 12, 18, 4), IsEnabled = false, Focusable = false,
    };

    // Actions

    private void Reveal(IReadOnlyCollection<int> ids)
    {
        foreach (var item in _model.Items.Where(i => ids.Contains(i.Id)).Take(5))
        {
            var exists = File.Exists(item.ContentPath) || Directory.Exists(item.ContentPath);
            DesktopPlatform.Reveal(exists ? item.ContentPath : item.DownloadDirectory);
        }
    }

    private void Remove(bool withFiles) => _model.RequestRemove(Selected.ToList(), withFiles);

    public async void ChooseFiles()
    {
        var files = await StorageProvider.OpenFilePickerAsync(new FilePickerOpenOptions
        {
            Title = L.T("Выберите .torrent-файлы"),
            AllowMultiple = true,
            FileTypeFilter = [new FilePickerFileType("Torrent") { Patterns = ["*.torrent"] }],
        });
        _model.Open(files.Select(f => f.TryGetLocalPath()).OfType<string>().ToList());
    }

    private async void Paste()
    {
        if (Clipboard is null) return;
        var files = await Clipboard.TryGetFilesAsync();
        var paths = files?.Select(f => f.TryGetLocalPath()).OfType<string>().ToList();
        if (paths is { Count: > 0 }) _model.Open(paths);
        else _model.Paste(await Clipboard.TryGetTextAsync());
    }

    private async void CopyMagnets()
    {
        var links = _model.MagnetLinks(Selected);
        if (links.Length > 0 && Clipboard is not null) await Clipboard.SetTextAsync(links);
    }

    private bool FillMenu(ContextMenu menu)
    {
        var chosen = _model.Items.Where(i => Selected.Contains(i.Id)).ToList();
        if (chosen.Count == 0) return false;
        var suffix = chosen.Count > 1 ? $" ({chosen.Count})" : "";
        var items = new List<Control>();
        void Add(string title, Action action)
        {
            var item = new MenuItem { Header = title };
            item.Click += (_, _) => action();
            items.Add(item);
        }
        var ids = chosen.Select(i => i.Id).ToList();
        Add((chosen.Any(i => i.IsRunning) ? L.T("Пауза") : L.T("Продолжить")) + suffix, () => _model.TogglePause(ids));
        if (chosen.Any(i => i.Status == ItemStatus.Error))
            Add(L.T("Повторить") + suffix, () => chosen.Where(i => i.Status == ItemStatus.Error).ToList().ForEach(i => _model.Retry(i.Id)));
        Add(L.T("Показать в папке") + suffix, () => Reveal(ids));
        Add(L.T(chosen.Count > 1 ? "Скопировать magnet-ссылки" : "Скопировать magnet-ссылку") + suffix, CopyMagnets);
        items.Add(new Separator());
        Add(L.T("Удалить") + suffix, () => _model.RequestRemove(ids, false));
        Add(L.T("Удалить вместе с файлами") + suffix + "…", () => _model.RequestRemove(ids, true));
        menu.ItemsSource = items;
        return true;
    }

    private void OnKey(object? sender, KeyEventArgs e)
    {
        var control = e.KeyModifiers.HasFlag(KeyModifiers.Control) || e.KeyModifiers.HasFlag(KeyModifiers.Meta);
        Action? action = (control, e.Key) switch
        {
            (true, Key.O) => ChooseFiles,
            (true, Key.V) => Paste,
            (true, Key.T) => _model.ToggleLimit,
            (true, Key.R) => () => Reveal(Selected),
            (true, Key.C) => CopyMagnets,
            (true, Key.A) => () => _list.SelectAll(),
            (true, Key.OemComma) => () => _showSettings(),
            (true, Key.P) => _model.PauseOrResumeAll,
            (true, Key.D1) => () => _model.SetFilter(Filter.All),
            (true, Key.D2) => () => _model.SetFilter(Filter.Active),
            (true, Key.D3) => () => _model.SetFilter(Filter.Done),
            (false, Key.Space) when Selected.Count > 0 => () => _model.TogglePause(Selected.ToList()),
            (false, Key.Delete) => () => Remove(e.KeyModifiers.HasFlag(KeyModifiers.Shift)),
            _ => null,
        };
        if (action is null) return;
        e.Handled = true;
        action();
    }

    // Drag and drop

    private void OnDragOver(object? sender, DragEventArgs e)
    {
        var accepted = e.DataTransfer.TryGetFiles() is not null || e.DataTransfer.TryGetText() is not null;
        e.DragEffects = accepted ? DragDropEffects.Copy : DragDropEffects.None;
        Dragging(accepted);
    }

    private void OnDrop(object? sender, DragEventArgs e)
    {
        Dragging(false);
        var paths = e.DataTransfer.TryGetFiles()?.Select(f => f.TryGetLocalPath()).OfType<string>().ToList();
        if (paths is { Count: > 0 }) _model.Open(paths);
        else if (e.DataTransfer.TryGetText() is { } text) _model.Open([text.Trim()]);
    }

    private void Dragging(bool active)
    {
        _dropOverlay.IsVisible = active && _model.Items.Count > 0;
        _emptyTitle.Text = active ? L.T("Отпустите, чтобы добавить") : L.T("Перетащите сюда .torrent-файл");
    }

    // Static parts

    private Control EmptyState()
    {
        var icon = new Glyph("download", 26).Paint(Glyph.BrushProperty, "accent");
        var tile = new Border { Width = 56, Height = 56, CornerRadius = new CornerRadius(14), Child = icon }
            .Paint(Border.BackgroundProperty, "accentSoft");
        _emptyTitle.Text = L.T("Перетащите сюда .torrent-файл");
        var choose = Ui.Button(L.T("Выбрать файл…"), ChooseFiles, primary: true);
        var column = Ui.Column(14, tile, _emptyTitle, Ui.Text(L.T("или вставьте magnet-ссылку: Ctrl+V"), color: "sub"), choose);
        foreach (var child in column.Children) child.HorizontalAlignment = HorizontalAlignment.Center;
        var dashes = new Rectangle { RadiusX = 16, RadiusY = 16, StrokeThickness = 2, StrokeDashArray = [3, 3] }
            .Paint(Shape.StrokeProperty, "dropZone");
        column.Margin = new Thickness(32, 48);
        return new Panel
        {
            Width = 440, HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center,
            Children = { dashes, column },
        };
    }

    private static Border DropOverlay()
    {
        var text = Ui.Text(L.T("Отпустите, чтобы добавить"), weight: FontWeight.SemiBold, color: "onAccent");
        var pill = new Border
        {
            Child = text, Padding = new Thickness(18, 12), CornerRadius = new CornerRadius(12),
            HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center,
        }.Paint(Border.BackgroundProperty, "accent");
        return new Border
        {
            Child = pill, IsVisible = false, IsHitTestVisible = false, Margin = new Thickness(6),
            BorderThickness = new Thickness(3), CornerRadius = new CornerRadius(9),
        }.Paint(Border.BorderBrushProperty, "accent").Paint(Border.BackgroundProperty, "accentSoft");
    }

    private Border Banner()
    {
        var yes = Ui.Button(L.T("Открывать в TorrMoz"), () =>
        {
            _model.Settings.AskedToBeDefaultApp = true;
            _model.SettingsChanged();
            if (OperatingSystem.IsWindows()) Associations.MakeDefault();
        }, primary: true);
        var no = Ui.Button(L.T("Не сейчас"), () =>
        {
            _model.Settings.AskedToBeDefaultApp = true;
            _model.SettingsChanged();
        });
        var text = Ui.Column(3,
            Ui.Text(L.T("Открывать торренты в TorrMoz?"), weight: FontWeight.SemiBold),
            Ui.Wrapped(L.T("Тогда magnet-ссылки и файлы .torrent будут открываться здесь. Windows может открыть «Параметры», чтобы вы подтвердили выбор.")));
        var grid = new Grid { ColumnDefinitions = new ColumnDefinitions("*,Auto"), ColumnSpacing = 14 };
        grid.Children.Add(text.Column(0));
        grid.Children.Add(Ui.Row(8, no, yes).Column(1));
        return new Border
        {
            Child = grid, IsVisible = false, Margin = new Thickness(16, 12), Padding = new Thickness(16, 14),
            CornerRadius = new CornerRadius(12),
        }.Paint(Border.BackgroundProperty, "accentSoft");
    }
}
