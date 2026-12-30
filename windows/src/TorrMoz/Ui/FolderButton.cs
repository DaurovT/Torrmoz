using Avalonia.Controls;
using Avalonia.Platform.Storage;
using TorrMoz.Core;

namespace TorrMoz.App.Ui;

/// <summary>"Save to": recent folders and "Other folder…".</summary>
public sealed class FolderButton : DropDownButton
{
    protected override Type StyleKeyOverride => typeof(DropDownButton);

    private readonly Settings _settings;
    private readonly Action<string> _chosen;

    public FolderButton(Settings settings, string folder, Action<string> chosen)
    {
        (_settings, _chosen) = (settings, chosen);
        var menu = new MenuFlyout();
        menu.Opening += (_, _) => Fill(menu);
        Flyout = menu;
        Show(folder);
    }

    private void Show(string folder)
    {
        var name = Path.GetFileName(Path.TrimEndingDirectorySeparator(folder));
        Content = Ui.Row(7, new Glyph("folder"), new TextBlock { Text = name.Length > 0 ? name : folder });
        ToolTip.SetTip(this, folder);
    }

    private void Choose(string folder)
    {
        Show(folder);
        _chosen(folder);
    }

    private void Fill(MenuFlyout menu)
    {
        menu.Items.Clear();
        foreach (var folder in _settings.FolderChoices)
        {
            var item = new MenuItem { Header = folder };
            item.Click += (_, _) => Choose(folder);
            menu.Items.Add(item);
        }
        menu.Items.Add(new Separator());
        var other = new MenuItem { Header = L.T("Другая папка…") };
        other.Click += async (_, _) =>
        {
            var storage = TopLevel.GetTopLevel(this)!.StorageProvider;
            var picked = await storage.OpenFolderPickerAsync(new FolderPickerOpenOptions { Title = L.T("Выбрать") });
            if (picked.FirstOrDefault()?.TryGetLocalPath() is { } path) Choose(path);
        };
        menu.Items.Add(other);
    }
}
