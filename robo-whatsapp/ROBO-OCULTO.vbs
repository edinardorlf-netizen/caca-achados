' Liga o robô do WhatsApp sem janela (saída em robo.log).
' Usado pelo início do Windows e pelo vigia de 5 em 5 minutos: se já estiver rodando, não faz nada
' (duas cópias com a mesma sessão do WhatsApp derrubam a conexão).
Set fso = CreateObject("Scripting.FileSystemObject")
pasta = fso.GetParentFolderName(WScript.ScriptFullName)
If fso.FileExists(pasta & "\DESLIGADO.flag") Then WScript.Quit
Set wmi = GetObject("winmgmts:\\.\root\cimv2")
Set lista = wmi.ExecQuery("SELECT CommandLine FROM Win32_Process WHERE Name='cmd.exe' OR Name='node.exe'")
For Each p In lista
  If Not IsNull(p.CommandLine) Then
    If InStr(1, p.CommandLine, pasta & "\INICIAR-LOG.bat", 1) > 0 Then WScript.Quit
  End If
Next
Set sh = CreateObject("WScript.Shell")
sh.CurrentDirectory = pasta
sh.Run "cmd /c """ & pasta & "\INICIAR-LOG.bat""", 0, False
