# Para SO o robo do WhatsApp desta pasta: o laco (INICIAR-LOG.bat ou INICIAR.bat) e tudo o que ele abriu
# (node e o Chrome do robo), com taskkill /T. Nunca mata todo node.exe: o robo de lances do LicitaPro roda no
# mesmo computador e tem o proprio PARAR.bat. (01/12/2026: antes parava so o laco INICIAR-LOG e os filhos diretos.)
$p = $PSScriptRoot.ToLower()
$lacos = Get-CimInstance Win32_Process -Filter "Name='cmd.exe'" | Where-Object {
  $_.CommandLine -and ($_.CommandLine.ToLower().Contains($p + '\iniciar-log.bat') -or $_.CommandLine.ToLower().Contains($p + '\iniciar.bat'))
}
foreach ($c in $lacos) { taskkill /PID $c.ProcessId /T /F 2>$null | Out-Null }
Write-Host ("Lacos do robo do WhatsApp parados: " + @($lacos).Count)
