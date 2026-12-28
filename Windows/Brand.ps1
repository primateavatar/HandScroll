Add-Type -AssemblyName System.Drawing
New-Item -Type Directory -Force stage/Assets | Out-Null
foreach ($n in 44,50,150,256,300) {
    $bitmap=[Drawing.Bitmap]::new($n,$n)
    $g=[Drawing.Graphics]::FromImage($bitmap)
    $g.SmoothingMode='AntiAlias'
    $g.Clear([Drawing.Color]::FromArgb(214,255,72))
    $g.ScaleTransform($n/1254,$n/1254)
    $brush=[Drawing.SolidBrush]::new([Drawing.Color]::FromArgb(16,17,15))
    [xml]$master=Get-Content "$PSScriptRoot/app/mark.svg" -Raw
    $shapes=$master.GetElementsByTagName('path')
    if($shapes.Count -ne 3){throw 'Unexpected icon format'}
    foreach($shape in $shapes){
        $tokens=$shape.GetAttribute('d') -split '\s+'
        if($tokens[0] -ne 'M'){throw 'Missing start point'}
        $figure=[Drawing.Drawing2D.GraphicsPath]::new()
        $x=[single]$tokens[1]; $y=[single]$tokens[2]
        for($i=3;$i -lt $tokens.Length-1;$i+=7){
            if($tokens[$i] -ne 'C'){throw 'Expected cubic'}
            $figure.AddBezier($x,$y,[single]$tokens[$i+1],[single]$tokens[$i+2],[single]$tokens[$i+3],[single]$tokens[$i+4],[single]$tokens[$i+5],[single]$tokens[$i+6])
            $x=[single]$tokens[$i+5]; $y=[single]$tokens[$i+6]
        }
        $figure.CloseFigure()
        $g.FillPath($brush,$figure)
        $figure.Dispose()
    }
    $path="$PSScriptRoot/stage/Assets/Logo$n.png"
    $bitmap.Save($path,[Drawing.Imaging.ImageFormat]::Png)
    $brush.Dispose();$g.Dispose();$bitmap.Dispose()
    if ($n -eq 256) {
        $bytes=[IO.File]::ReadAllBytes($path)
        $icon=[IO.BinaryWriter]::new([IO.File]::Create("$PSScriptRoot/logo.ico"))
        $icon.Write([byte[]](0,0,1,0,1,0,0,0,0,0,1,0,32,0))
        $icon.Write([int]$bytes.Length);$icon.Write([int]22);$icon.Write($bytes);$icon.Dispose()
    }
}
