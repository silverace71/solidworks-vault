using System.Net;
using System.Net.Http.Headers;
using System.Text;
using System.Text.Json;
using SwVault.Core.Auth;
using SwVault.Core.Hosts;
using SwVault.Core.Util;
using SwVault.Core.Vault;

namespace SwVault.Core.Client;

/// <summary>
/// <c>team.json</c>, shipped inside a team's install package by the server setup
/// (server/linux/setup.sh). It tells a fresh install which vault to join, so members only
/// sign in with a user name and password.
/// </summary>
public sealed class TeamConfig
{
    public const string FileName = "team.json";

    public string Name { get; set; } = "Vault";
    public string VaultUrl { get; set; } = "";

    /// <summary>Optional previous URL for a verified, identity-preserving migration after an update.</summary>
    public string? PreviousVaultUrl { get; set; }

    /// <summary>Opt-in non-Cloudflare Gitea origin for LFS uploads over 100 MB.
    /// Must serve the SAME Gitea repository. Does not make uploads direct-to-R2.</summary>
    public string? LfsUploadOrigin { get; set; }

    /// <summary>1.4 coordinator: multipart uploads go directly to private R2, never through the Tunnel.</summary>
    public bool DirectR2Uploads { get; set; }

    public string LocalRoot { get; set; } = @"C:\SWVault\Vault";
    public string? SolidworksVersion { get; set; }

    /// <summary>Server login that initializes the vault on first sign-in and becomes its admin.</summary>
    public string? Admin { get; set; }

    /// <summary>Optional invite code baked into a package (package.ps1 -InviteCode); new members then only pick a user name and password.</summary>
    public string? InviteCode { get; set; }

    /// <summary>Download every file right after the first sign-in.</summary>
    public bool DownloadAllOnJoin { get; set; } = true;

    public static string UserConfigPath => Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "SwVault", FileName);

    /// <summary>Fetch the public configuration from the user-selected HTTPS origin, before sending any credentials.</summary>
    public static async Task<TeamConfig> DiscoverAsync(string address, CancellationToken ct = default)
    {
        if (!address.Contains("://")) address = "https://" + address;
        if (!Uri.TryCreate(address.Trim(), UriKind.Absolute, out var origin) || origin.Scheme != Uri.UriSchemeHttps ||
            origin.UserInfo.Length != 0 || origin.Query.Length != 0 || origin.Fragment.Length != 0)
            throw new ArgumentException("Enter your team's HTTPS vault server address.");
        var data = await ReadPublicBytesAsync(new Uri(origin.GetLeftPart(UriPartial.Authority) + "/swvault-invites/team-config"), 65536, TimeSpan.FromSeconds(20), ct).ConfigureAwait(false);
        return ParseDiscovery(origin, Encoding.UTF8.GetString(data));
    }

    private static async Task<byte[]> ReadPublicBytesAsync(Uri url, int limit, TimeSpan timeout, CancellationToken ct)
    {
        using var deadline = CancellationTokenSource.CreateLinkedTokenSource(ct);
        deadline.CancelAfter(timeout);
        using var http = new HttpClient(new HttpClientHandler { AllowAutoRedirect = false }) { Timeout = timeout };
        using var response = await http.GetAsync(url, HttpCompletionOption.ResponseHeadersRead, deadline.Token).ConfigureAwait(false);
        response.EnsureSuccessStatusCode();
        using var stream = await response.Content.ReadAsStreamAsync(deadline.Token).ConfigureAwait(false);
        using var buffer = new MemoryStream();
        var chunk = new byte[4096];
        int count;
        while ((count = await stream.ReadAsync(chunk.AsMemory(), deadline.Token).ConfigureAwait(false)) != 0)
        {
            if (buffer.Length + count > limit) throw new InvalidDataException("Server response is too large.");
            buffer.Write(chunk, 0, count);
        }
        return buffer.ToArray();
    }

    public static string UserIconPath => Path.Combine(Path.GetDirectoryName(UserConfigPath)!, "team-icon.png");

    /// <summary>Optional branding; failure never prevents sign-in. Called only after the user confirms the server.</summary>
    public async Task TryFetchIconAsync(CancellationToken ct = default)
    {
        try
        {
            var origin = new Uri(VaultUrl);
            var bytes = await ReadPublicBytesAsync(new Uri(origin.GetLeftPart(UriPartial.Authority) + "/swvault-invites/team-icon"), 128 * 1024, TimeSpan.FromSeconds(5), ct).ConfigureAwait(false);
            if (bytes.Length < 24 || !bytes.AsSpan(0, 8).SequenceEqual(new byte[] { 137, 80, 78, 71, 13, 10, 26, 10 }) ||
                Encoding.ASCII.GetString(bytes, 12, 4) != "IHDR") return;
            var width = System.Buffers.Binary.BinaryPrimitives.ReadUInt32BigEndian(bytes.AsSpan(16, 4));
            var height = System.Buffers.Binary.BinaryPrimitives.ReadUInt32BigEndian(bytes.AsSpan(20, 4));
            if (width is < 1 or > 512 || height is < 1 or > 512) return;
            Directory.CreateDirectory(Path.GetDirectoryName(UserIconPath)!);
            File.WriteAllBytes(UserIconPath + ".tmp", bytes);
            File.Move(UserIconPath + ".tmp", UserIconPath, overwrite: true);
        }
        catch (Exception) { /* optional branding */ }
    }

    internal static TeamConfig ParseDiscovery(Uri origin, string json)
    {
        var team = Json.Deserialize<TeamConfig>(json) ?? throw new InvalidDataException("Missing team configuration.");
        if (!Uri.TryCreate(team.VaultUrl, UriKind.Absolute, out var vault) || vault.Scheme != Uri.UriSchemeHttps ||
            vault.GetLeftPart(UriPartial.Authority) != origin.GetLeftPart(UriPartial.Authority) || vault.UserInfo.Length != 0 ||
            vault.Query.Length != 0 || vault.Fragment.Length != 0 || !vault.AbsolutePath.EndsWith(".git", StringComparison.OrdinalIgnoreCase))
            throw new InvalidDataException("The server advertised an invalid or different vault address.");
        if (string.IsNullOrWhiteSpace(team.Name) || string.IsNullOrWhiteSpace(team.LocalRoot) || !Path.IsPathFullyQualified(team.LocalRoot) ||
            team.LocalRoot.StartsWith(@"\\", StringComparison.Ordinal) ||
            Path.GetFullPath(team.LocalRoot).TrimEnd('\\') == Path.GetPathRoot(team.LocalRoot)?.TrimEnd('\\'))
            throw new InvalidDataException("The server advertised an invalid local workspace.");
        // Discovery must never silently arm an old-host migration or alternate upload host.
        team.PreviousVaultUrl = null;
        team.LfsUploadOrigin = null;
        team.InviteCode = null;
        return team;
    }

    public void SaveForCurrentUser()
    {
        Directory.CreateDirectory(Path.GetDirectoryName(UserConfigPath)!);
        var temp = UserConfigPath + ".tmp";
        File.WriteAllText(temp, Json.Serialize(this));
        File.Move(temp, UserConfigPath, overwrite: true);
    }

    /// <summary>team.json next to the program, one folder up (package root), or in %ProgramData%\SwVault.</summary>
    public static TeamConfig? Load()
    {
        var candidates = new[]
        {
            Path.Combine(AppContext.BaseDirectory, FileName),
            Path.Combine(AppContext.BaseDirectory, "..", FileName),
            Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData), "SwVault", FileName),
            UserConfigPath,
        };
        foreach (var path in candidates)
        {
            if (!File.Exists(path)) continue;
            var config = Json.Deserialize<TeamConfig>(File.ReadAllText(path));
            if (config != null && !string.IsNullOrWhiteSpace(config.VaultUrl)) return config;
        }
        return null;
    }
}

public static class TeamJoin
{
    /// <summary>
    /// Signs in to the team's vault with a user name and password: creates a SwVault access token
    /// on the server (so the password is never stored), connects the vault, and initializes it
    /// when the team admin signs in to a brand-new vault.
    /// </summary>
    public static async Task<VaultSession> JoinAsync(VaultManager manager, TeamConfig team, string userName, string password, CancellationToken ct = default)
    {
        var token = await CreateTokenAsync(new Uri(team.VaultUrl), userName, password, ct).ConfigureAwait(false);
        var session = await manager.AddAsync(team.VaultUrl, team.LocalRoot, new Credential(userName, token), ct).ConfigureAwait(false);
        if (!session.Head.HasConfig)
        {
            var login = session.User?.Login ?? userName;
            if (!string.IsNullOrEmpty(team.Admin) && !string.Equals(team.Admin, login, StringComparison.OrdinalIgnoreCase))
                throw VaultException.Conflict($"The vault hasn't been set up yet. Ask {team.Admin} to sign in first, then try again.");
            var config = VaultConfig.CreateDefault(team.Name, team.LocalRoot, login, team.SolidworksVersion);
            await session.InitializeAsync(config, ct).ConfigureAwait(false);
            await session.SyncAsync(ct: ct).ConfigureAwait(false);
            manager.UpdateName(session.VaultId, team.Name);
        }
        return session;
    }

    /// <summary>Gitea: POST /api/v1/users/{user}/tokens with the password (HTTP Basic).</summary>
    public static async Task<string> CreateTokenAsync(Uri vaultUrl, string userName, string password, CancellationToken ct)
    {
        var apiBase = new Uri(HostAdapters.ParseRemote(vaultUrl).Base, "api/v1/");
        var tokenName = $"SwVault {Environment.MachineName} {DateTime.Now:yyyy-MM-dd HHmmss}";
        var body = JsonSerializer.Serialize(new { name = tokenName, scopes = new[] { "write:repository", "write:issue", "read:user", "read:organization" } });
        using var http = new HttpClient { Timeout = TimeSpan.FromSeconds(60) };
        using var request = new HttpRequestMessage(HttpMethod.Post, new Uri(apiBase, $"users/{Uri.EscapeDataString(userName)}/tokens"))
        {
            Content = new StringContent(body, Encoding.UTF8, "application/json"),
        };
        request.Headers.Authorization = new AuthenticationHeaderValue("Basic", Convert.ToBase64String(Encoding.UTF8.GetBytes($"{userName}:{password}")));
        request.Headers.UserAgent.Add(new ProductInfoHeaderValue("SwVault", "0.1"));

        HttpResponseMessage response;
        try
        {
            response = await http.SendAsync(request, ct).ConfigureAwait(false);
        }
        catch (Exception ex) when (ex is HttpRequestException or TaskCanceledException)
        {
            throw VaultException.Offline($"Can't reach the vault server at {vaultUrl.Host}. Check your internet connection ({ex.Message}).", ex);
        }
        using (response)
        {
            var raw = await response.Content.ReadAsStringAsync(ct).ConfigureAwait(false);
            if (response.StatusCode is HttpStatusCode.Unauthorized or HttpStatusCode.Forbidden)
                throw VaultException.Unauthorized("Wrong user name or password.");
            if (!response.IsSuccessStatusCode)
                throw new VaultException(Protocol.ErrorCodes.Internal, $"The server couldn't create an access token (HTTP {(int)response.StatusCode}): {raw}");
            using var doc = JsonDocument.Parse(raw);
            var token = HostAdapters.GetString(doc.RootElement, "sha1") ?? HostAdapters.GetString(doc.RootElement, "token");
            return string.IsNullOrEmpty(token) ? throw new VaultException(Protocol.ErrorCodes.Internal, "The server's token response had no token.") : token;
        }
    }
}
