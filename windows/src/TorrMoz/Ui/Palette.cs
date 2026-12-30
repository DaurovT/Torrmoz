using Avalonia;
using Avalonia.Controls;
using Avalonia.Controls.Presenters;
using Avalonia.Controls.Primitives;
using Avalonia.Layout;
using Avalonia.Markup.Xaml.MarkupExtensions;
using Avalonia.Themes.Fluent;
using Avalonia.Media;
using Avalonia.Styling;
using TorrMoz.Core;

namespace TorrMoz.App.Ui;

/// <summary>Colors from the design canvas (light / dark) as theme resources.</summary>
public static class Palette
{
    private static readonly Dictionary<string, (uint Light, uint Dark)> Colors = new()
    {
        ["window"] = (0xFFFFFF, 0x1E1E20),
        ["chrome"] = (0xF7F7F9, 0x242427),
        ["border"] = (0xE8E8ED, 0x34343A),
        ["text"] = (0x1D1D1F, 0xECECEF),
        ["sub"] = (0x636368, 0xA3A3AA),
        ["track"] = (0xECECF1, 0x3A3A40),
        ["green"] = (0x1B7A36, 0x4CC46E),
        ["red"] = (0xC0291B, 0xFF7262),
        ["gray"] = (0x8E8E93, 0x8E8E95),
        ["amberRing"] = (0xD18A00, 0xE9A23B),
        ["amberText"] = (0x8A5A00, 0xF5B940),
        ["dropZone"] = (0xC7C7CC, 0x48484D),
        ["orange"] = (0xD9641E, 0xD9641E),
        ["purple"] = (0x7357E8, 0x8C74F0),
        ["onAccent"] = (0xFFFFFF, 0xFFFFFF),
    };

    public static (uint Light, uint Dark) AccentColors(Accent accent) => accent switch
    {
        Accent.Blue => (0x0B5FD1, 0x3B82F6),
        Accent.Teal => (0x0F766E, 0x2DB3A6),
        Accent.Orange => (0xC2410C, 0xF07A3C),
        _ => (0x4F46E5, 0x6D66F0),
    };

    public static Color Rgb(uint hex, byte alpha = 255) => Color.FromArgb(alpha, (byte)(hex >> 16), (byte)(hex >> 8), (byte)hex);

    public static void Apply(Application app, Accent accent)
    {
        foreach (var variant in new[] { ThemeVariant.Light, ThemeVariant.Dark })
        {
            var dark = variant == ThemeVariant.Dark;
            var dictionary = new ResourceDictionary();
            foreach (var (key, value) in Colors)
                dictionary[key] = new SolidColorBrush(Rgb(dark ? value.Dark : value.Light));
            var pair = AccentColors(accent);
            var color = Rgb(dark ? pair.Dark : pair.Light);
            dictionary["accent"] = new SolidColorBrush(color);
            dictionary["accentSoft"] = new SolidColorBrush(color, 0.1);
            // A quiet selection in the list, so status colors stay readable on it.
            dictionary["SystemControlHighlightListAccentLowBrush"] = new SolidColorBrush(color, dark ? 0.24 : 0.12);
            dictionary["SystemControlHighlightListAccentMediumBrush"] = new SolidColorBrush(color, dark ? 0.3 : 0.17);
            dictionary["SystemControlHighlightListAccentHighBrush"] = new SolidColorBrush(color, dark ? 0.36 : 0.2);
            app.Resources.ThemeDictionaries[variant] = dictionary;
        }
        // The Fluent theme takes its own accent from these.
        var light = Rgb(AccentColors(accent).Light);
        foreach (var key in new[] { "SystemAccentColor", "SystemAccentColorDark1", "SystemAccentColorDark2", "SystemAccentColorDark3", "SystemAccentColorLight1", "SystemAccentColorLight2", "SystemAccentColorLight3" })
            app.Resources[key] = light;
    }

    /// <summary>Fluent plus the few adjustments every window shares.</summary>
    public static void AddStyles(Application app)
    {
        app.Styles.Add(new FluentTheme());
        app.Styles.Add(new Style(x => x.Is<Button>())
        {
            Setters = { new Setter(Button.VerticalContentAlignmentProperty, VerticalAlignment.Center) },
        });
        // Toolbar buttons stay flat when disabled; filters are flat until chosen.
        app.Styles.Add(new Style(x => x.OfType<Button>().Class("flat").Class(":disabled").Template().OfType<ContentPresenter>())
        {
            Setters = { new Setter(ContentPresenter.BackgroundProperty, Brushes.Transparent) },
        });
        app.Styles.Add(new Style(x => x.OfType<ToggleButton>().Class("filter").Template().OfType<ContentPresenter>())
        {
            Setters = { new Setter(ContentPresenter.BackgroundProperty, Brushes.Transparent) },
        });
        app.Styles.Add(new Style(x => x.OfType<ToggleButton>().Class("filter").Class(":pointerover").Template().OfType<ContentPresenter>())
        {
            Setters = { new Setter(ContentPresenter.BackgroundProperty, new SolidColorBrush(Colors_Hover)) },
        });
        app.Styles.Add(new Style(x => x.OfType<ToggleButton>().Class("filter").Class(":checked").Template().OfType<ContentPresenter>())
        {
            Setters = { new Setter(ContentPresenter.BackgroundProperty, new DynamicResourceExtension("accent")) },
        });
    }

    private static readonly Color Colors_Hover = Color.FromArgb(0x24, 0x80, 0x80, 0x88);

    /// <summary>Binds a brush property to a theme resource, so it follows light/dark and the accent.</summary>
    public static T Paint<T>(this T control, AvaloniaProperty property, string key) where T : Control
    {
        control[!property] = control.GetResourceObservable(key).ToBinding();
        return control;
    }
}
