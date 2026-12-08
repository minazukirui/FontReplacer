using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text;
using BepInEx;
using BepInEx.Logging;
using BepInEx.Unity.IL2CPP;
using HarmonyLib;
using TMPro;
using UnityEngine;
using UnityEngine.TextCore.LowLevel;

namespace SourceHanSansUI;

[BepInPlugin(Plugin.GUID, "Font Replacer", "1.4.0")]
public class Plugin : BasePlugin
{
    public const string GUID = "local.sfm.fontfolder";

    // GB2312 全集 + ASCII，构建时由脚本注入
    private const string FullCharset = "@@CHARSET@@";

    internal static ManualLogSource L;
    internal static TMP_FontAsset FolderFont;

    private static bool _tried;
    private static bool _built;
    private static int _errors;

    private static int _sweeps;
    internal static int _setterHits;
    private static int _textHits;

    public override void Load()
    {
        L = Log;
        try
        {
            Harmony.CreateAndPatchAll(typeof(Plugin).Assembly);
            L.LogInfo("FontReplacer 1.4.0 loaded: 全量烘焙版，字体来自 <GameRoot>\\Fonts");
        }
        catch (Exception e)
        {
            L.LogError("Harmony patch failed: " + e);
        }
    }

    internal static TMP_FontAsset EnsureFont()
    {
        if (_built) return FolderFont;
        if (_tried) return FolderFont;
        _tried = true;

        try
        {
            string dir = Path.Combine(Paths.GameRootPath, "Fonts");
            if (!Directory.Exists(dir))
            {
                L.LogError($"字体目录不存在：{dir}（插件不生效）");
                return null;
            }

            string path = Directory.EnumerateFiles(dir, "*.*", SearchOption.TopDirectoryOnly)
                .Where(f => f.EndsWith(".ttf", StringComparison.OrdinalIgnoreCase)
                         || f.EndsWith(".otf", StringComparison.OrdinalIgnoreCase))
                .OrderBy(f => f, StringComparer.OrdinalIgnoreCase)
                .FirstOrDefault();

            if (path == null)
            {
                L.LogError($"字体目录里没有 .ttf/.otf：{dir}（插件不生效）");
                return null;
            }

            var src = new Font(path);
            if (src == null)
            {
                L.LogError($"无法从路径创建 Font：{path}");
                return null;
            }
            UnityEngine.Object.DontDestroyOnLoad(src);

            var asset = TMP_FontAsset.CreateFontAsset(
                src, 90, 9, GlyphRenderMode.SDFAA, 2048, 2048, AtlasPopulationMode.Dynamic, true);

            if (asset == null)
            {
                L.LogError("TMP_FontAsset.CreateFontAsset 返回 null（插件不生效）");
                return null;
            }

            asset.name = "FontFolder_Baked";
            UnityEngine.Object.DontDestroyOnLoad(asset);
            asset.isMultiAtlasTexturesEnabled = true;

            string charset = LoadCharset(dir);
            var sw = System.Diagnostics.Stopwatch.StartNew();
            try
            {
                bool ok = asset.TryAddCharacters(charset, out string missing);
                sw.Stop();
                int missingCount = string.IsNullOrEmpty(missing) ? 0 : missing.Length;
                int pages = asset.atlasTextures != null ? asset.atlasTextures.Length : 0;
                L.LogInfo($"全量烘焙：字符 {charset.Length}，耗时 {sw.ElapsedMilliseconds} ms，成功={ok}，缺字={missingCount}，图集页数={pages}");
                if (missingCount > 0)
                    L.LogWarning($"缺字示例：{missing.Substring(0, Math.Min(20, missing.Length))}");
            }
            catch (Exception e)
            {
                sw.Stop();
                L.LogWarning($"全量烘焙失败（{sw.ElapsedMilliseconds} ms），退回动态生成：" + e.Message);
            }

            FolderFont = asset;
            _built = true;
            L.LogInfo($"已从路径加载字体（文件名忽略）：{path}");

            try
            {
                var settings = TMP_Settings.instance;
                if (settings != null)
                {
                    settings.m_defaultFontAsset = asset;
                    L.LogInfo("TMP_Settings.m_defaultFontAsset 已替换");
                }
            }
            catch (Exception e)
            {
                L.LogWarning("设置 TMP 默认字体失败（不影响逐文本替换）：" + e.Message);
            }
        }
        catch (Exception e)
        {
            L.LogError("加载 Fonts 目录字体失败：" + e);
        }

        return FolderFont;
    }

    private static string LoadCharset(string dir)
    {
        // 允许 Fonts\charset.txt 覆盖默认字符集（一行/一串都行）
        try
        {
            string custom = Path.Combine(dir, "charset.txt");
            if (File.Exists(custom))
            {
                string raw = File.ReadAllText(custom, Encoding.UTF8);
                var set = new HashSet<char>();
                foreach (char c in raw)
                    if (!char.IsControl(c) && c != '\uFEFF') set.Add(c);
                if (set.Count > 0)
                {
                    L.LogInfo($"使用自定义字符集 charset.txt：{set.Count} 个字符");
                    return new string(set.ToArray());
                }
            }
        }
        catch (Exception e)
        {
            L.LogWarning("读取 charset.txt 失败，使用内置字符集：" + e.Message);
        }
        return FullCharset;
    }

    internal static bool IsIconFont(TMP_FontAsset f)
    {
        if (f == null) return false;
        string n = f.name ?? "";
        return n.IndexOf("sprite", StringComparison.OrdinalIgnoreCase) >= 0
            || n.IndexOf("icon", StringComparison.OrdinalIgnoreCase) >= 0;
    }

    internal static void Apply(TMP_Text text)
    {
        if (text == null) return;
        try
        {
            var f = EnsureFont();
            if (f == null) return;
            if (text.font != f && !IsIconFont(text.font))
                text.font = f;
        }
        catch (Exception e)
        {
            if (_errors++ < 5)
                L.LogWarning($"替换文本字体失败（{text.GetType().Name}）：{e.Message}");
        }
    }

    internal static void Sweep()
    {
        try
        {
            _sweeps++;
            if (_sweeps % 60 != 0) return;
            if (Time.frameCount > 600) return;

            var f = FolderFont;
            if (f == null || !_built) return;

            TMP_Text[] all = Resources.FindObjectsOfTypeAll<TMP_Text>();
            if (all == null) return;

            int changed = 0, total = 0;
            foreach (var t in all)
            {
                if (t == null) continue;
                total++;
                if (t.font == f || IsIconFont(t.font)) continue;
                t.font = f;
                changed++;
            }

            if (changed > 0 || _sweeps % 300 == 0)
                L.LogInfo($"兜底扫描：TMP 文本 {total} 个，改字体 {changed} 个，帧 {Time.frameCount}");
        }
        catch (Exception e)
        {
            if (_errors++ < 5)
                L.LogWarning("扫描替换失败：" + e.Message);
        }
    }

    internal static void CountTextHit(TMP_Text t)
    {
        if (_textHits++ == 0)
            L.LogInfo($"set_text 前换字体：{t.GetType().Name} \"{t.gameObject.name}\"");
    }
}

[HarmonyPatch(typeof(TextMeshProUGUI), nameof(TextMeshProUGUI.OnEnable))]
internal static class PatchUGUIOnEnable
{
    private static void Postfix(TextMeshProUGUI __instance) => Plugin.Apply(__instance);
}

[HarmonyPatch(typeof(TextMeshPro), nameof(TextMeshPro.OnEnable))]
internal static class PatchTMPOnEnable
{
    private static void Postfix(TextMeshPro __instance) => Plugin.Apply(__instance);
}

// 只在前 10 秒每帧驱动一次扫描
[HarmonyPatch(typeof(Canvas), "SendWillRenderCanvases")]
internal static class PatchCanvasPump
{
    private static void Postfix() => Plugin.Sweep();
}

// 在游戏赋值之前就把 value 换成我们的字体
[HarmonyPatch(typeof(TMP_Text), "set_font")]
internal static class PatchFontSetter
{
    private static int _logged;

    private static bool Prefix(TMP_Text __instance, ref TMP_FontAsset value)
    {
        try
        {
            var f = Plugin.FolderFont;
            if (f == null || value == null || value == f) return true;
            if (Plugin.IsIconFont(value)) return true;

            if (_logged < 8)
            {
                _logged++;
                Plugin.L.LogInfo($"set_font 拦截：{__instance.GetType().Name} \"{__instance.gameObject.name}\" {value.name} -> 我们的字体");
            }

            value = f;
            Plugin._setterHits++;
        }
        catch { }
        return true;
    }
}

// 文本内容变化前先把字体设成我们的
[HarmonyPatch(typeof(TMP_Text), "set_text")]
internal static class PatchTextSetter
{
    private static bool _busy;

    private static void Prefix(TMP_Text __instance)
    {
        if (_busy) return;
        try
        {
            var f = Plugin.FolderFont;
            if (f == null || __instance == null) return;
            if (__instance.font == f || Plugin.IsIconFont(__instance.font)) return;

            _busy = true;
            try { __instance.font = f; }
            catch { }
            finally { _busy = false; }

            Plugin.CountTextHit(__instance);
        }
        catch { }
    }
}
