using SwVault.Core.Client;

namespace SwVault.Agent;

/// <summary>Universal installer first-run: discover local settings, then use the existing sign-in form.</summary>
internal sealed class ConnectTeamForm : Form
{
    private readonly TextBox _address = new() { Width = 410, PlaceholderText = "https://vault.example.org" };
    private readonly Button _connect = new() { Text = "Connect", AutoSize = true };
    private readonly Button _later = new() { Text = "Later", AutoSize = true, DialogResult = DialogResult.Cancel };
    private readonly Label _status = new() { AutoSize = true, MaximumSize = new Size(410, 0) };

    public ConnectTeamForm()
    {
        Text = "SwVault - Connect to your team";
        StartPosition = FormStartPosition.CenterScreen;
        FormBorderStyle = FormBorderStyle.FixedDialog;
        MaximizeBox = false;
        MinimizeBox = false;
        AutoSize = true;
        AutoSizeMode = AutoSizeMode.GrowAndShrink;
        Icon = AppIcon.Create();
        var layout = new FlowLayoutPanel { AutoSize = true, AutoSizeMode = AutoSizeMode.GrowAndShrink,
            FlowDirection = FlowDirection.TopDown, WrapContents = false, Padding = new Padding(20), Dock = DockStyle.Fill };
        layout.Controls.Add(new Label { Text = "Enter the HTTPS server address supplied by your team administrator.", AutoSize = true, MaximumSize = new Size(410, 0) });
        layout.Controls.Add(_address);
        var buttons = new FlowLayoutPanel { AutoSize = true };
        buttons.Controls.Add(_connect);
        buttons.Controls.Add(_later);
        layout.Controls.Add(buttons);
        layout.Controls.Add(_status);
        Controls.Add(layout);
        AcceptButton = _connect;
        CancelButton = _later;
        _connect.Click += async (_, _) => await ConnectAsync();
    }

    private async Task ConnectAsync()
    {
        _connect.Enabled = _later.Enabled = false;
        _status.Text = "Retrieving team settings...";
        try
        {
            var team = await TeamConfig.DiscoverAsync(_address.Text.Trim());
            if (IsDisposed) return;
            if (MessageBox.Show(this, $"Connect to {team.Name}?\nServer: {team.VaultUrl}\nWorkspace: {team.LocalRoot}\n\nOnly continue if you trust this server.",
                "Confirm vault", MessageBoxButtons.YesNo, MessageBoxIcon.Question) != DialogResult.Yes)
            {
                _status.Text = "Connection cancelled.";
                return;
            }
            team.SaveForCurrentUser();
            await team.TryFetchIconAsync();
            if (IsDisposed) return;
            DialogResult = DialogResult.OK;
            Close();
        }
        catch (Exception ex)
        {
            if (!IsDisposed) _status.Text = "Connection failed: " + ex.Message;
        }
        finally
        {
            if (!IsDisposed) _connect.Enabled = _later.Enabled = true;
        }
    }
}
