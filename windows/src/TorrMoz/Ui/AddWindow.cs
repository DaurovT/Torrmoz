using Avalonia;
using Avalonia.Controls;
using Avalonia.Input;
using Avalonia.Layout;
using Avalonia.Media;
using TorrMoz.Core;

namespace TorrMoz.App.Ui;

/// <summary>The add window: pick files and a folder. Enter adds, Esc cancels.</summary>
public sealed class AddWindow : Window
{
    private readonly AddRequest _request;
    private readonly TextBlock _title = Ui.Text(size: 15, weight: FontWeight.SemiBold);
    private readonly TextBlock _subtitle = Ui.Text(size: 12, color: "sub");
    private readonly ContentControl _files = new();
    private readonly TextBlock _summary = Ui.Wrapped("");
    private readonly StackPanel _rows = new();
    private readonly CheckBox _all = new();
    private readonly Border _list;
    private readonly CheckBox _subfolder = new();
    private readonly TextBlock _ownFolder = Ui.Wrapped("");
    private bool _decided;

    public AddWindow(AppModel model, AddRequest request)
    {
        _request = request;
        Title = L.T("Добавить торрент");
        Width = 580;
        SizeToContent = SizeToContent.Height;
        CanResize = false;
        WindowStartupLocation = WindowStartupLocation.CenterOwner;
        this.Paint(BackgroundProperty, "window");
        _title.TextTrimming = TextTrimming.CharacterEllipsis;
        _list = new Border
        {
            MaxHeight = 290, BorderThickness = new Thickness(1), CornerRadius = new CornerRadius(8), ClipToBounds = true,
            Child = new ScrollViewer { Content = _rows },
        }.Paint(Border.BorderBrushProperty, "border");

        var folder = new FolderButton(model.Settings, request.Folder, path =>
        {
            request.Folder = path;
            UpdateSummary();
        });
        var cancel = Ui.Button(L.T("Отмена"), Close);
        var add = Ui.Button(L.T("Добавить"), () =>
        {
            _decided = true;
            model.Confirm(request);
            Close();
        }, primary: true);
        add.IsDefault = true;
        cancel.IsCancel = true;
        var buttons = Ui.Row(10, cancel, add);
        buttons.HorizontalAlignment = HorizontalAlignment.Right;

        var saveTo = Ui.Row(12, Ui.Text(L.T("Сохранить в"), color: "sub"), folder);
        _subfolder.IsCheckedChanged += (_, _) => request.Subfolder = _subfolder.IsChecked == true;
        var body = Ui.Column(18, Ui.Column(3, _title, _subtitle), _files, Ui.Column(8, saveTo, _subfolder, _ownFolder), _summary, buttons);
        body.Margin = new Thickness(24);
        Content = body;

        _all.Content = L.T("Выбрать все");
        _all.Click += (_, _) =>
        {
            // From "partly" a click selects everything.
            var indices = Enumerable.Range(0, _request.Files.Count).ToArray();
            _request.SetWanted(indices, _request.CheckState(indices) != true);
            RenderRows();
        };

        request.Loaded += Render;
        Closed += (_, _) =>
        {
            request.Loaded -= Render;
            if (!_decided) model.Cancel(request);
        };
        KeyDown += (_, e) => { if (e.Key == Key.Escape) Close(); };
        Render();
    }

    private void Render()
    {
        _title.Text = _request.Name;
        if (!_request.HasMetadata)
        {
            _subtitle.Text = L.T("Magnet-ссылка  ·  размер пока неизвестен");
            var waiting = Ui.Column(12,
                new ProgressBar { IsIndeterminate = true, Width = 160 },
                Ui.Text(L.T("Получаем список файлов…"), weight: FontWeight.Medium),
                Ui.Wrapped(L.T("Обычно занимает несколько секунд. Можно не ждать: «Добавить» скачает раздачу целиком, файлы потом можно будет отключить.")));
            waiting.VerticalAlignment = VerticalAlignment.Center;
            waiting.Margin = new Thickness(40, 0);
            _files.Content = new Border { Height = 240, BorderThickness = new Thickness(1), CornerRadius = new CornerRadius(8), Child = waiting }
                .Paint(Border.BorderBrushProperty, "border");
        }
        else
        {
            var count = Plural.Files(_request.Files.Count);
            var folders = _request.FolderCount;
            _subtitle.Text = (folders > 0 ? Plural.Folders(folders) + ", " : "") + count + "  ·  " + Format.Size(_request.TotalBytes);
            (_all.Parent as Panel)?.Children.Remove(_all);
            (_list.Parent as Panel)?.Children.Remove(_list);
            var column = Ui.Column(8);
            if (_request.Files.Count > 1)
            {
                _all.Margin = new Thickness(12, 0);
                column.Children.Add(_all);
            }
            column.Children.Add(_list);
            _files.Content = column;
            RenderRows();
        }
        _subfolder.IsVisible = _request.SubfolderName is not null;
        if (_request.SubfolderName is { } name)
            _subfolder.Content = new TextBlock { Text = L.T("Создать подпапку «{0}»", name), TextWrapping = TextWrapping.Wrap };
        _ownFolder.IsVisible = _request.OwnFolder is not null;
        if (_request.OwnFolder is { } own) _ownFolder.Text = L.T("Файлы лягут в отдельную папку «{0}»", own);
        UpdateSummary();
    }

    private void RenderRows()
    {
        _rows.Children.Clear();
        var hasFolders = _request.FolderCount > 0;
        // A torrent with tens of thousands of files would freeze the window; folders still cover the rest.
        foreach (var row in _request.Tree().Take(2000))
        {
            var line = new DockPanel { Height = 36, Margin = new Thickness(12 + row.Depth * 22, 0, 12, 0) };
            if (row.IsFolder)
            {
                var open = _request.Expanded.Contains(row.Key);
                var toggle = Ui.IconButton(open ? "down" : "right", L.T(open ? "Свернуть" : "Развернуть"), () =>
                {
                    if (!_request.Expanded.Remove(row.Key)) _request.Expanded.Add(row.Key);
                    RenderRows();
                });
                toggle.Width = toggle.Height = 22;
                ((Glyph)toggle.Content!).Width = ((Glyph)toggle.Content!).Height = 11;
                line.Children.Add(toggle.Dock(Avalonia.Controls.Dock.Left));
            }
            else if (hasFolders)
            {
                line.Children.Add(new Panel { Width = 22 }.Dock(Avalonia.Controls.Dock.Left));
            }
            var size = Ui.Text(Format.Size(row.Size), 12, color: "sub").Dock(Avalonia.Controls.Dock.Right);
            line.Children.Add(size);
            var name = Ui.Text(row.Name, weight: row.IsFolder ? FontWeight.SemiBold : FontWeight.Normal);
            name.TextTrimming = TextTrimming.CharacterEllipsis;
            var check = new CheckBox { Content = name, IsChecked = _request.CheckState(row.Indices) };
            check.Click += (_, _) =>
            {
                _request.SetWanted(row.Indices, _request.CheckState(row.Indices) != true);
                RenderRows();
            };
            line.Children.Add(check);
            _rows.Children.Add(line);
        }
        _all.IsChecked = _request.CheckState(Enumerable.Range(0, _request.Files.Count).ToArray());
        UpdateSummary();
    }

    private void UpdateSummary()
    {
        _summary.IsVisible = _request.HasMetadata;
        if (!_request.HasMetadata) return;
        var free = ErrorText.FreeSpace(_request.Folder);
        var text = L.T("Выбрано {0} из {1}  ·  {2}  ·  свободно {3}", _request.SelectedCount, _request.Files.Count,
            Format.Size(_request.SelectedBytes), free is { } f ? Format.Size(f) : "—");
        var short_ = free is { } space && _request.SelectedBytes > space;
        if (short_) text += ". " + L.T("Не хватает {0} — снимите галочки или выберите другую папку.", Format.Size(_request.SelectedBytes - free!.Value));
        _summary.Text = text;
        _summary.Paint(TextBlock.ForegroundProperty, short_ ? "red" : "sub");
    }
}
