using System;
using System.Collections.Generic;
using System.IO;
using System.Text;
using BepInEx;
using UnityEngine;

namespace SourceHanSansUI;

internal static class FontConfig
{
    public static string Language = "";
    public static int PointSize = 64;
    public static int AtlasSize = 2048;

    public static string FilePath
    {
        get
        {
            try
            {
                string loc = typeof(Plugin).Assembly.Location;
                if (!string.IsNullOrEmpty(loc))
                    return Path.Combine(Path.GetDirectoryName(loc)!, "FontReplacer.cfg");
            }
            catch { }
            return Path.Combine(Paths.PluginPath, "FontReplacer", "FontReplacer.cfg");
        }
    }

    public static void Load()
    {
        try
        {
            if (!File.Exists(FilePath))
            {
                WriteDefault();
                return;
            }
            foreach (string raw in File.ReadAllLines(FilePath, Encoding.UTF8))
            {
                string line = raw.Trim();
                if (line.Length == 0 || line[0] == '#' || line[0] == ';') continue;
                int eq = line.IndexOf('=');
                if (eq <= 0) continue;
                string key = line.Substring(0, eq).Trim().ToLowerInvariant();
                string val = line.Substring(eq + 1).Trim();
                if (key == "language")
                {
                    Language = val;
                }
                else if (key == "pointsize")
                {
                    if (int.TryParse(val, out int ps)) PointSize = Math.Clamp(ps, 8, 200);
                }
                else if (key == "atlassize")
                {
                    if (int.TryParse(val, out int at)) AtlasSize = Math.Clamp(at, 1024, 4096);
                }
            }
        }
        catch (Exception e)
        {
            Plugin.L.LogWarning("Failed to read config, using defaults: " + e.Message);
        }
    }

    private static void WriteDefault()
    {
        string text =
@"# 采样尺寸越大字越清晰，但烘焙更慢、图集页数和显存占用更多。
# 默认：64，可填 8~200
#
# Larger size, sharper text, but slower bake, more atlas pages and VRAM it uses.
# Default: 64, range 8~200

PointSize = 64

# 图集尺寸越大单页装字越多、总页数越少，但单页显存占用越大。
# 默认：2048，可填 1024 / 2048 / 4096
# 非英语环境下，PointSize 96以下用 2048，96 以上时用 4096。
# 在英语环境下，无脑用1024。
#
# Larger atlas, more glyphs fit per page and fewer pages in total, but each page uses more VRAM.
# Default: 2048, options 1024 / 2048 / 4096
# For non-English languages, use 2048 when PointSize <= 96, and 4096 when it is above 96.
# If you are using English, just 1024.

AtlasSize = 2048

# 如果你的内存和显存很小，非英语环境也可以尝试 PointSize = 32 | AtlasSize = 1024
#
# If you have weak PC with tiny RAM or VRAM, you can also try PointSize = 32 | AtlasSize = 1024 for non-English languages.

# 留空自动检测系统语言，填入缩写来指定语言，默认：留空
# 支持语言：zh / ja / ko / en
#
# Leave empty to auto-detect the system language; fill in a language code abbreviation to force it. Default: empty
# Supported languages: zh / ja / ko / en

Language =
";
        try
        {
            Directory.CreateDirectory(Path.GetDirectoryName(FilePath)!);
            File.WriteAllText(FilePath, text, new UTF8Encoding(false));
        }
        catch (Exception e)
        {
            Plugin.L.LogWarning("Failed to write default config: " + e.Message);
        }
    }
}

internal static class LanguageDetect
{
    public static string Lang = "en";
    public static string Source = "SYS";

    public static void Detect()
    {
        string raw = (FontConfig.Language ?? "").Trim();
        if (raw.Length > 0)
        {
            string n = Normalize(raw);
            if (n != null)
            {
                Lang = n;
                Source = "CFG";
                return;
            }
            Plugin.L.LogWarning($"Unknown language '{raw}' in config, falling back to system language");
        }

        Lang = FromSystem() ?? "en";
        Source = "SYS";
    }

    private static string FromSystem() => Normalize(Application.systemLanguage.ToString());

    public static string Normalize(string raw)
    {
        if (string.IsNullOrEmpty(raw)) return null;
        string s = raw.Trim().ToLowerInvariant();
        if (s.Contains("japan") || s.Contains("日本語") || s == "ja" || s == "jp") return "ja";
        if (s.Contains("korean") || s.Contains("한국") || s == "ko" || s == "kr") return "ko";
        if (s.Contains("chinese") || s.Contains("中文") || s == "zh" || s == "zh-cn" || s == "zh-hans") return "zh";
        if (s.Contains("english") || s == "en") return "en";
        return null;
    }
}

internal static class CharsetProvider
{
    public static string Get(string lang, string fontsDir)
    {
        string dir = Path.Combine(fontsDir, "PreBakeCharsets");
        string file = Path.Combine(dir, lang + ".txt");
        try
        {
            if (File.Exists(file))
            {
                string cached = File.ReadAllText(file, Encoding.UTF8);
                if (cached.Length > 0)
                {
                    Plugin.L.LogInfo($"Charset cache hit: {file} ({cached.Length} chars)");
                    return cached;
                }
            }

            string builtin = Builtin(lang);
            try
            {
                Directory.CreateDirectory(dir);
                File.WriteAllText(file, builtin, new UTF8Encoding(false));
                Plugin.L.LogInfo($"Charset cache written: {file} ({builtin.Length} chars)");
            }
            catch (Exception ce)
            {
                Plugin.L.LogWarning("Failed to write charset cache: " + ce.Message);
            }
            return builtin;
        }
        catch (Exception e)
        {
            Plugin.L.LogWarning("Charset cache failed, using builtin: " + e.Message);
            return Builtin(lang);
        }
    }

    public static string Builtin(string lang)
    {
        switch (lang)
        {
            case "ja": return CharsetData.Ja;
            case "ko": return CharsetData.Ko;
            case "zh": return Plugin.BuiltinFullCharset;
            default: return CharsetData.Latin;
        }
    }
}
