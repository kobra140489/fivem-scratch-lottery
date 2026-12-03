# Rebuilds the dispenser models (stream/*.ydr, *.ytyp) from atlas.html + gen.js.
# Needs: Microsoft Edge, Node.js, and a folder containing CodeWalker.Core.dll,
# SharpDX.dll and SharpDX.Mathematics.dll (build CodeWalker.Core from source).
#
#   powershell -ExecutionPolicy Bypass -File build.ps1 -CodeWalkerDir "C:\path\to\dlls"
param(
    [Parameter(Mandatory = $true)][string]$CodeWalkerDir,
    [string]$WorkDir = (Join-Path $env:TEMP 'scratch_lottery_model'),
    [string]$StreamDir = ''
)
$ErrorActionPreference = 'Stop'
if (-not $StreamDir) { $StreamDir = Join-Path $PSScriptRoot '..\..\scratch_lottery\stream' }
New-Item -ItemType Directory -Force $WorkDir | Out-Null
New-Item -ItemType Directory -Force $StreamDir | Out-Null
$StreamDir = (Resolve-Path $StreamDir).Path

# 1. texture sheet -> PNG (headless Edge)
$edge = @("${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe", "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe") |
    Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $edge) { throw 'Microsoft Edge not found' }
$png = Join-Path $WorkDir 'atlas.png'
if (Test-Path $png) { Remove-Item $png }
$url = 'file:///' + ((Join-Path $PSScriptRoot 'atlas.html') -replace '\\', '/' -replace ' ', '%20')
Start-Process $edge -Wait -ArgumentList '--headless=new', '--disable-gpu', '--hide-scrollbars', '--force-device-scale-factor=1',
    "--user-data-dir=`"$WorkDir\edgeprofile`"", '--window-size=1024,1024', "--screenshot=`"$png`"", "`"$url`""
if (-not (Test-Path $png)) { throw 'Edge did not produce the texture screenshot' }

# 2. PNG -> DDS (DXT1 + mipmaps)
Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition @'
using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.IO;
using System.Runtime.InteropServices;

public static class LotteryDds
{
    static ushort To565(int r, int g, int b) { return (ushort)(((r >> 3) << 11) | ((g >> 2) << 5) | (b >> 3)); }

    static byte[] Encode(Bitmap bmp)
    {
        int w = bmp.Width, h = bmp.Height;
        var data = bmp.LockBits(new Rectangle(0, 0, w, h), ImageLockMode.ReadOnly, PixelFormat.Format32bppArgb);
        var px = new byte[w * h * 4];
        Marshal.Copy(data.Scan0, px, 0, px.Length);
        bmp.UnlockBits(data);
        int bw = Math.Max(1, (w + 3) / 4), bh = Math.Max(1, (h + 3) / 4);
        var o = new byte[bw * bh * 8];
        var blk = new int[16, 3];
        for (int by = 0; by < bh; by++)
        for (int bx = 0; bx < bw; bx++)
        {
            int rmin = 255, gmin = 255, bmin = 255, rmax = 0, gmax = 0, bmax = 0;
            for (int k = 0; k < 16; k++)
            {
                int x = Math.Min(w - 1, bx * 4 + (k & 3)), y = Math.Min(h - 1, by * 4 + (k >> 2));
                int i = (y * w + x) * 4;
                int b = px[i], g = px[i + 1], r = px[i + 2];
                blk[k, 0] = r; blk[k, 1] = g; blk[k, 2] = b;
                if (r < rmin) rmin = r; if (g < gmin) gmin = g; if (b < bmin) bmin = b;
                if (r > rmax) rmax = r; if (g > gmax) gmax = g; if (b > bmax) bmax = b;
            }
            // pick the diagonal of the colour box that fits the block best
            int cRG = 0, cRB = 0;
            int mr = (rmin + rmax) / 2, mg = (gmin + gmax) / 2, mb = (bmin + bmax) / 2;
            for (int k = 0; k < 16; k++)
            {
                cRG += (blk[k, 0] - mr) * (blk[k, 1] - mg);
                cRB += (blk[k, 0] - mr) * (blk[k, 2] - mb);
            }
            int g0 = gmax, g1 = gmin, b0 = bmax, b1 = bmin;
            if (cRG < 0) { g0 = gmin; g1 = gmax; }
            if (cRB < 0) { b0 = bmin; b1 = bmax; }
            ushort c0 = To565(rmax, g0, b0), c1 = To565(rmin, g1, b1);
            int e0r = rmax, e0g = g0, e0b = b0, e1r = rmin, e1g = g1, e1b = b1;
            if (c0 < c1) { var t = c0; c0 = c1; c1 = t; int q; q = e0r; e0r = e1r; e1r = q; q = e0g; e0g = e1g; e1g = q; q = e0b; e0b = e1b; e1b = q; }
            uint bits = 0;
            if (c0 != c1)
            {
                var pal = new int[4, 3];
                pal[0, 0] = e0r; pal[0, 1] = e0g; pal[0, 2] = e0b;
                pal[1, 0] = e1r; pal[1, 1] = e1g; pal[1, 2] = e1b;
                for (int c = 0; c < 3; c++) { pal[2, c] = (2 * pal[0, c] + pal[1, c]) / 3; pal[3, c] = (pal[0, c] + 2 * pal[1, c]) / 3; }
                for (int k = 0; k < 16; k++)
                {
                    int best = 0, bd = int.MaxValue;
                    for (int p = 0; p < 4; p++)
                    {
                        int dr = blk[k, 0] - pal[p, 0], dg = blk[k, 1] - pal[p, 1], db = blk[k, 2] - pal[p, 2];
                        int d = dr * dr + dg * dg + db * db;
                        if (d < bd) { bd = d; best = p; }
                    }
                    bits |= (uint)best << (k * 2);
                }
            }
            int oi = (by * bw + bx) * 8;
            o[oi] = (byte)c0; o[oi + 1] = (byte)(c0 >> 8); o[oi + 2] = (byte)c1; o[oi + 3] = (byte)(c1 >> 8);
            o[oi + 4] = (byte)bits; o[oi + 5] = (byte)(bits >> 8); o[oi + 6] = (byte)(bits >> 16); o[oi + 7] = (byte)(bits >> 24);
        }
        return o;
    }

    public static int Convert(string pngPath, string ddsPath)
    {
        using (var src = new Bitmap(pngPath))
        using (var fs = File.Create(ddsPath))
        using (var bw = new BinaryWriter(fs))
        {
            int w = src.Width, h = src.Height, mips = 1;
            for (int s = Math.Max(w, h); s > 1; s >>= 1) mips++;
            bw.Write(0x20534444); bw.Write(124); bw.Write(0x000A1007);
            bw.Write(h); bw.Write(w); bw.Write(Math.Max(1, (w + 3) / 4) * Math.Max(1, (h + 3) / 4) * 8);
            bw.Write(0); bw.Write(mips);
            for (int i = 0; i < 11; i++) bw.Write(0);
            bw.Write(32); bw.Write(4); bw.Write(0x31545844);
            for (int i = 0; i < 5; i++) bw.Write(0);
            bw.Write(0x00401008);
            for (int i = 0; i < 4; i++) bw.Write(0);
            for (int m = 0; m < mips; m++)
            {
                int mw = Math.Max(1, w >> m), mh = Math.Max(1, h >> m);
                using (var lvl = new Bitmap(mw, mh, PixelFormat.Format32bppArgb))
                {
                    using (var g = Graphics.FromImage(lvl))
                    {
                        g.InterpolationMode = InterpolationMode.HighQualityBicubic;
                        g.PixelOffsetMode = PixelOffsetMode.HighQuality;
                        g.CompositingMode = CompositingMode.SourceCopy;
                        using (var ia = new ImageAttributes())
                        {
                            ia.SetWrapMode(WrapMode.TileFlipXY);
                            g.DrawImage(src, new Rectangle(0, 0, mw, mh), 0, 0, w, h, GraphicsUnit.Pixel, ia);
                        }
                    }
                    bw.Write(Encode(lvl));
                }
            }
            return mips;
        }
    }
}
'@
$xmlDir = Join-Path $WorkDir 'xml'
New-Item -ItemType Directory -Force $xmlDir | Out-Null
$mips = [LotteryDds]::Convert($png, (Join-Path $xmlDir 'scratch_lottery_atlas.dds'))
"texture: $mips mip levels"

# 3. geometry -> CodeWalker XML
& node (Join-Path $PSScriptRoot 'gen.js') $xmlDir
if ($LASTEXITCODE -ne 0) { throw 'gen.js failed' }

# 4. XML -> GTA resource files
foreach ($dll in 'SharpDX.dll', 'SharpDX.Mathematics.dll', 'CodeWalker.Core.dll') {
    [Reflection.Assembly]::LoadFrom((Join-Path $CodeWalkerDir $dll)) | Out-Null
}
Get-ChildItem $xmlDir -Filter *.ydr.xml | ForEach-Object {
    $doc = New-Object System.Xml.XmlDocument
    $doc.Load($_.FullName)
    $bytes = [CodeWalker.GameFiles.XmlMeta]::GetYdrData($doc, $xmlDir)
    $dest = Join-Path $StreamDir ($_.Name -replace '\.xml$', '')
    [IO.File]::WriteAllBytes($dest, $bytes)
    "{0}  {1:N0} bytes" -f (Split-Path $dest -Leaf), $bytes.Length
}
$doc = New-Object System.Xml.XmlDocument
$doc.Load((Join-Path $xmlDir 'scratch_lottery.ytyp.xml'))
$bytes = [CodeWalker.GameFiles.XmlMeta]::GetRSCData($doc)
[IO.File]::WriteAllBytes((Join-Path $StreamDir 'scratch_lottery.ytyp'), $bytes)
"scratch_lottery.ytyp  {0:N0} bytes" -f $bytes.Length
