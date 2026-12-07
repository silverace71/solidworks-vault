using System.Text.Json;
using SwVault.Core.Client;

namespace SwVault.Core.Tests;

public class TeamDiscoveryTests
{
    private static readonly Uri Origin = new("https://vault.example.org");
    private static string Config(string url, string root = @"C:\SWVault\Test") => JsonSerializer.Serialize(new
    {
        name = "Test", vaultUrl = url, localRoot = root, directR2Uploads = true,
        inviteCode = "never-save", previousVaultUrl = "https://old.example.org/test/cad.git"
    });

    [Fact]
    public void SameOriginConfigIsAcceptedWithoutMigrationHints()
    {
        var team = TeamConfig.ParseDiscovery(Origin, Config("https://vault.example.org/test/cad.git"));
        Assert.True(team.DirectR2Uploads);
        Assert.Null(team.PreviousVaultUrl);
        Assert.Null(team.InviteCode);
        Assert.Equal(@"C:\SWVault\Test", team.LocalRoot);
    }

    [Theory]
    [InlineData("https://elsewhere.example.org/test/cad.git")]
    [InlineData("http://vault.example.org/test/cad.git")]
    [InlineData("https://user:pass@vault.example.org/test/cad.git")]
    public void RejectOtherOriginOrEmbeddedCredentials(string url) =>
        Assert.Throws<InvalidDataException>(() => TeamConfig.ParseDiscovery(Origin, Config(url)));

    [Theory]
    [InlineData(@"C:\")]
    [InlineData(@"relative\folder")]
    [InlineData(@"\\server\share")]
    public void RejectInvalidWorkspace(string root) =>
        Assert.Throws<InvalidDataException>(() => TeamConfig.ParseDiscovery(Origin, Config("https://vault.example.org/test/cad.git", root)));
}
