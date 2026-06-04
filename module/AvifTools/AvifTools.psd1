@{
    RootModule        = 'AvifTools.psm1'
    ModuleVersion     = '0.2.0'
    GUID              = 'b3f1c8a2-7d4e-4a6b-9c1f-2e5a8d0b4f73'
    Author            = 'NexRush'
    CompanyName       = 'NexRush'
    Copyright         = '(c) 2026 NexRush. MIT License.'
    Description       = 'Convert videos to small animated AVIF (Discord/web friendly) and remove backgrounds from AVIF using ffmpeg + SVT-AV1, ImageMagick, and optional rembg. Cross-platform: Windows PowerShell 5.1 and PowerShell 7+ on macOS/Linux.'

    PowerShellVersion = '5.1'

    FunctionsToExport = @('Convert-ToAvif', 'Remove-AvifBackground')
    CmdletsToExport   = @()
    VariablesToExport = @()
    AliasesToExport   = @('avifconvert', 'remove-avif-bg')

    PrivateData       = @{
        PSData = @{
            Tags         = @('avif', 'ffmpeg', 'svt-av1', 'video', 'gif', 'discord', 'imagemagick', 'rembg', 'background-removal', 'cross-platform')
            LicenseUri   = 'https://github.com/NexRushVr/optimized-discord-gifs-avif/blob/main/LICENSE'
            ProjectUri   = 'https://github.com/NexRushVr/optimized-discord-gifs-avif'
            ReleaseNotes = '0.2.0: add target-file-size mode to Convert-ToAvif (-TargetSizeMB) with auto resolution/fps levers, floors, and a -Plan dry run. 0.1.0: initial release of Convert-ToAvif and Remove-AvifBackground.'
        }
    }
}
