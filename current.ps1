$files = @(
  "src/net/net_protocol.h", "src/net/net.h", "src/net/net_session.c", "src/net/net_transport.c",
  "src/audio/audio.h", "src/audio/audio.c",
  "src/entities/projectile.h", "src/entities/projectile.c",
  "src/render/shaders.h", "src/render/shaders.c",
  "src/core/game_state.h", "src/core/game_state.c",
  "src/core/app.h", "src/core/app.c"
)
($files | Where-Object { Test-Path $_ } | ForEach-Object { "===== $_ =====`r`n" + (Get-Content $_ -Raw) }) -join "`r`n" |
  Set-Content "$env:USERPROFILE\Desktop\phase6c1_context.txt" -Encoding UTF8