using InfraLauncher.Core.Models;

namespace InfraLauncher.Core;

/// <summary>本体の部品の選び分け。</summary>
public static class ComponentSelection
{
    /// <summary>サーバーが追加したもの（連動盤のデータなど）の部品のid。</summary>
    public const string ExtraId = "extra";

    /// <summary>
    /// 落とすファイルを選ぶ。部品の一覧がなければ全部。
    /// 必須の部品と、部品の指定がないファイルはいつも落とす。componentsがnullなら推奨の部品、あればその部品も落とす。
    /// カスタム（componentsあり）でも、選んだときになかった部品（knownにないもの）は、推奨なら落とす
    /// （あとからサーバーが足したものが、カスタムの人にだけ届かないことのないように）。
    /// </summary>
    public static List<PaksetFile> SelectFiles(PaksetIndex index, IReadOnlyCollection<string>? components, IReadOnlyCollection<string>? known = null)
    {
        if (index.Components is not { Count: > 0 })
        {
            return index.Files;
        }
        var selected = index.Components
            .Where(c => c.Required || (components is null ? c.Recommended : components.Contains(c.Id) || c.Recommended && IsNew(c.Id, known)))
            .Select(c => c.Id)
            .ToHashSet(StringComparer.Ordinal);
        return index.Files.Where(f => f.Component is null || selected.Contains(f.Component)).ToList();
    }

    /// <summary>カスタムを選んだときになかった部品か。記録がなければ、サーバーが追加したものだけをそう扱う。</summary>
    public static bool IsNew(string id, IReadOnlyCollection<string>? known) =>
        known is null ? id == ExtraId : !known.Contains(id);

    /// <summary>部品ごとの合計サイズ（バイト）。部品の指定がないファイルは必須として数えない。</summary>
    public static Dictionary<string, long> SizeByComponent(PaksetIndex index) =>
        index.Files.Where(f => f.Component is not null)
            .GroupBy(f => f.Component!)
            .ToDictionary(g => g.Key, g => g.Sum(f => f.Size));
}
