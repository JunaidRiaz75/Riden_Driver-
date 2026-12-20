Add-Type -AssemblyName System.Drawing
$img = [System.Drawing.Image]::FromFile("c:\projects\riden_driver_app\assets\logo1.png")
# Adding 30% padding to "zoom out" and prevent cutting
$newWidth = [int]($img.Width * 1.3)
$newHeight = [int]($img.Height * 1.3)
$bmp = New-Object System.Drawing.Bitmap($newWidth, $newHeight)
$g = [System.Drawing.Graphics]::FromImage($bmp)
$g.Clear([System.Drawing.Color]::Black)
$x = ($newWidth - $img.Width) / 2
$y = ($newHeight - $img.Height) / 2
$g.DrawImage($img, $x, $y)
$bmp.Save("c:\projects\riden_driver_app\assets\logo1_padded.png", [System.Drawing.Imaging.ImageFormat]::Png)
$g.Dispose()
$bmp.Dispose()
$img.Dispose()
