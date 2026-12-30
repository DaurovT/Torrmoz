using Avalonia;
using Avalonia.Controls;
using Avalonia.Layout;
using Avalonia.Media;
using TorrMoz.Core;

namespace TorrMoz.App.Ui;

/// <summary>Alert or confirmation. Esc is always the safe choice.</summary>
public sealed class MessageWindow : Window
{
    public MessageWindow(string title, string? message = null, string? action = null, Action? confirmed = null)
    {
        Title = "TorrMoz";
        Width = 440;
        SizeToContent = SizeToContent.Height;
        CanResize = false;
        WindowStartupLocation = WindowStartupLocation.CenterOwner;
        this.Paint(BackgroundProperty, "window");

        var heading = Ui.Wrapped(title, 15, "text");
        heading.FontWeight = FontWeight.SemiBold;
        var close = Ui.Button(action is null ? "OK" : L.T("Отмена"), Close, primary: action is null);
        close.IsCancel = true;
        var buttons = Ui.Row(10, close);
        buttons.HorizontalAlignment = HorizontalAlignment.Right;
        if (action is not null)
            buttons.Children.Add(Ui.Button(action, () => { Close(); confirmed?.Invoke(); }, primary: true));
        var body = Ui.Column(12, heading);
        if (message is not null) body.Children.Add(Ui.Wrapped(message, 13));
        body.Children.Add(buttons);
        body.Margin = new Thickness(24);
        Content = body;
    }
}
