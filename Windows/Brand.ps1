Add-Type -AssemblyName System.Drawing
New-Item -Type Directory -Force stage/Assets | Out-Null
foreach ($n in 44,50,150,256,300) {
    $bitmap=[Drawing.Bitmap]::new($n,$n)
    $g=[Drawing.Graphics]::FromImage($bitmap)
    $g.SmoothingMode='AntiAlias'
    $g.Clear([Drawing.Color]::FromArgb(214,255,72))
    $g.ScaleTransform($n/824,$n/824)
    $g.TranslateTransform(-100,-100)
    $pen=[Drawing.Pen]::new([Drawing.Color]::FromArgb(16,17,15),105)
    $pen.StartCap=$pen.EndCap='Round'
    $g.DrawLine($pen,461,564,347,311);$g.DrawLine($pen,533,564,645,270)
    $g.DrawLine($pen,319,586,380,662);$g.DrawLine($pen,669,538,698,601)
    $g.FillEllipse($pen.Brush,324,469,420,340)
    $pen.Color=[Drawing.Color]::FromArgb(214,255,72);$pen.Width=45
    $g.DrawLine($pen,630,567,493,604);$g.DrawLine($pen,493,604,535,666)
    $path="$PSScriptRoot/stage/Assets/Logo$n.png"
    $bitmap.Save($path,[Drawing.Imaging.ImageFormat]::Png)
    $pen.Dispose();$g.Dispose();$bitmap.Dispose()
    if ($n -eq 256) {
        $bytes=[IO.File]::ReadAllBytes($path)
        $icon=[IO.BinaryWriter]::new([IO.File]::Create("$PSScriptRoot/logo.ico"))
        $icon.Write([byte[]](0,0,1,0,1,0,0,0,0,0,1,0,32,0))
        $icon.Write([int]$bytes.Length);$icon.Write([int]22);$icon.Write($bytes);$icon.Dispose()
    }
}
