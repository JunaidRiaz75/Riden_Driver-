Add-Type -AssemblyName System.Drawing
$img = [System.Drawing.Image]::FromFile("c:\projects\riden_driver_app\assets\logo.png")
# Adaptive icons require the content to be in the center 66%. 
# 1.5 ratio adds 25% padding on each side.
$newWidth = [int]($img.Width * 1.5)
$newHeight = [int]($img.Height * 1.5)
$bmp = New-Object System.Drawing.Bitmap($newWidth, $newHeight)
$g = [System.Drawing.Graphics]::FromImage($bmp)
$g.Clear([System.Drawing.Color]::Black)
$x = ($newWidth - $img.Width) / 2
$y = ($newHeight - $img.Height) / 2
$g.DrawImage($img, $x, $y)
$bmp.Save("c:\projects\riden_driver_app\assets\logo_padded.png", [System.Drawing.Imaging.ImageFormat]::Png)
$g.Dispose()
$bmp.Dispose()
$img.Dispose()
