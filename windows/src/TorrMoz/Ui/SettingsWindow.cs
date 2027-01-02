using Avalonia;
using Avalonia.Controls;
using Avalonia.Controls.Shapes;
using Avalonia.Input;
using Avalonia.Media;
using TorrMoz.App.System;
using TorrMoz.Core;

namespace TorrMoz.App.Ui;

/// <summary>One page of settings.</summary>
public sealed class SettingsWindow : Window
{
    public SettingsWindow(AppModel model, Updater updater, Action accentChanged, Action restartToUpdate)
    {
        var settings = model.Settings;
        Title = L.T("Настройки");
        Width = 580;
        SizeToContent = SizeToContent.Height;
        CanResize = false;
        WindowStartupLocation = WindowStartupLocation.CenterOwner;
        this.Paint(BackgroundProperty, "window");
        KeyDown += (_, e) => { if (e.Key == Key.Escape) Close(); };

        var grid = new Grid { ColumnDefinitions = new ColumnDefinitions("Auto,*"), ColumnSpacing = 16, RowSpacing = 18, Margin = new Thickness(28) };
        void Add(string title, params Control[] controls)
        {
            var row = grid.RowDefinitions.Count;
            grid.RowDefinitions.Add(new RowDefinition(GridLength.Auto));
            var label = Ui.Text(title, color: "sub");
            label.VerticalAlignment = Avalonia.Layout.VerticalAlignment.Top;
            label.HorizontalAlignment = Avalonia.Layout.HorizontalAlignment.Right;
            label.Margin = new Thickness(0, 7, 0, 0);
            Grid.SetRow(label, row);
            var value = Ui.Column(4, controls).Column(1);
            Grid.SetRow(value, row);
            grid.Children.Add(label);
            grid.Children.Add(value);
        }
        CheckBox Check(string title, bool value, Action<bool> set)
        {
            var box = new CheckBox { Content = title, IsChecked = value };
            box.IsCheckedChanged += (_, _) => { set(box.IsChecked == true); model.SettingsChanged(); };
            return box;
        }
        Control Number(string title, decimal value, decimal step, string format, string unit, Action<decimal> set)
        {
            var input = new NumericUpDown { Value = value, Minimum = step, Maximum = 1_000_000, Increment = step, FormatString = format, Width = 140 };
            input.ValueChanged += (_, e) => { if (e.NewValue is { } v) { set(v); model.SettingsChanged(); } };
            var caption = Ui.Text(title);
            caption.Width = 90;
            return Ui.Row(8, caption, input, Ui.Text(unit, color: "sub"));
        }

        Add(L.T("Папка по умолчанию"), new FolderButton(settings, settings.DownloadFolder, folder =>
        {
            settings.DownloadFolder = folder;
            model.SettingsChanged();
        }));
        Add(L.T("При добавлении"),
            Check(L.T("Показывать окно добавления"), settings.ShowAddWindow, v => settings.ShowAddWindow = v),
            Ui.Wrapped(L.T("Если выключить, торрент сразу качается в папку по умолчанию")));
        Add(L.T("Лимит скорости"),
            Number(L.T("Скачивание"), (decimal)settings.LimitDownloadMBps, 0.1m, "0.#", L.T("МБ/с"), v => settings.LimitDownloadMBps = (double)v),
            Number(L.T("Отдача"), settings.LimitUploadKBps, 10, "0", L.T("КБ/с"), v => settings.LimitUploadKBps = Math.Max(1, (int)v)),
            Ui.Wrapped(L.T("Включается кнопкой «Лимит» или Ctrl+T")));
        Add(L.T("Список"),
            Check(L.T("Группировать по типу"), settings.GroupByType, v => settings.GroupByType = v),
            Ui.Wrapped(L.T("Видео, музыка, программы и игры — отдельными разделами")));
        Add(L.T("Раздача"),
            Check(L.T("Раздавать после загрузки"), settings.SeedAfterDownload, v => settings.SeedAfterDownload = v),
            Ui.Wrapped(L.T("Без ограничений, пока вы сами не поставите паузу")));
        Add(L.T("Сон"),
            Check(L.T("Не давать компьютеру засыпать во время загрузки"), settings.PreventSleep, v => settings.PreventSleep = v),
            Ui.Wrapped(L.T("Действует, только пока что-то качается")));
        Add(L.T("Значок в трее"),
            Check(L.T("Закрытое окно сворачивается в трей"), settings.ShowTrayIcon, v => settings.ShowTrayIcon = v));

        if (OperatingSystem.IsWindows())
            Add(L.T("Файлы и ссылки"),
                Ui.Row(0, Ui.Button(L.T("Открывать в TorrMoz"), () => { if (OperatingSystem.IsWindows()) Associations.MakeDefault(); })),
                Ui.Wrapped(L.T("Файлы .torrent и magnet-ссылки")));

        var status = Ui.Text(L.T("Версия {0}", updater.Version), 12, color: "sub");
        var restart = Ui.Button(L.T("Перезапустить и обновить"), restartToUpdate, primary: true);
        restart.IsVisible = updater.IsReady;
        Button check = null!;
        check = Ui.Button(L.T("Проверить обновления…"), async () =>
        {
            check.IsEnabled = false;
            status.Text = L.T("Проверяем…");
            status.Text = await updater.CheckAsync();
            restart.IsVisible = updater.IsReady;
            check.IsEnabled = true;
        });
        Add(L.T("Обновления"), Ui.Row(10, check, status), restart,
            Check(L.T("Проверять автоматически"), settings.AutomaticUpdates, v => settings.AutomaticUpdates = v));

        var swatches = Enum.GetValues<Accent>().Select(accent =>
        {
            var dot = new Ellipse { Width = 22, Height = 22, Fill = new SolidColorBrush(Palette.Rgb(Palette.AccentColors(accent).Light)) };
            var ring = new Border { Child = dot, Padding = new Thickness(2), BorderThickness = new Thickness(2), CornerRadius = new CornerRadius(17) };
            var button = new Button { Content = ring, Padding = default, Background = Brushes.Transparent };
            var name = L.T(accent switch { Accent.Blue => "Синий", Accent.Teal => "Бирюзовый", Accent.Orange => "Оранжевый", _ => "Индиго" });
            ToolTip.SetTip(button, name);
            Avalonia.Automation.AutomationProperties.SetName(button, name);
            return (accent, button, ring);
        }).ToList();
        void Mark()
        {
            foreach (var (accent, _, ring) in swatches)
                ring.BorderBrush = accent == settings.Accent ? new SolidColorBrush(Palette.Rgb(Palette.AccentColors(accent).Light)) : Brushes.Transparent;
        }
        foreach (var (accent, button, _) in swatches)
            button.Click += (_, _) => { settings.Accent = accent; accentChanged(); model.SettingsChanged(); Mark(); };
        Mark();
        Add(L.T("Акцентный цвет"), Ui.Row(6, swatches.Select(s => (Control)s.button).ToArray()));

        Content = grid;
    }
}
