Dim sFolder, sDir, oShell, fso
Dim envFilePath, envStream, envLine, eqPos, envKey, envVal

If WScript.Arguments.Count > 0 Then
    sFolder = WScript.Arguments(0)
Else
    sFolder = CreateObject("WScript.Shell").CurrentDirectory
End If

sDir = Left(WScript.ScriptFullName, InStrRev(WScript.ScriptFullName, "\") - 1)

Set oShell = CreateObject("WScript.Shell")
Set fso    = CreateObject("Scripting.FileSystemObject")

' Load every key=value from .env into the process environment
envFilePath = sDir & "\.env"
If fso.FileExists(envFilePath) Then
    Set envStream = fso.OpenTextFile(envFilePath, 1)
    Do While Not envStream.AtEndOfStream
        envLine = Trim(envStream.ReadLine())
        If Len(envLine) > 0 And Left(envLine, 1) <> "#" Then
            eqPos = InStr(envLine, "=")
            If eqPos > 0 Then
                envKey = Trim(Left(envLine, eqPos - 1))
                envVal = Trim(Mid(envLine, eqPos + 1))
                If (Left(envVal, 1) = """" And Right(envVal, 1) = """") Or _
                   (Left(envVal, 1) = "'" And Right(envVal, 1) = "'") Then
                    envVal = Mid(envVal, 2, Len(envVal) - 2)
                End If
                oShell.Environment("Process")(envKey) = envVal
            End If
        End If
    Loop
    envStream.Close
End If

oShell.Environment("Process")("FOLDER_PATH") = sFolder
oShell.CurrentDirectory = sDir

' Build when there is no build yet, or when the source has changed since the
' last one (an update was pulled), so the window never opens on old code.
' Otherwise skip the build so the window opens immediately.
Dim buildDir, stampPath, buildExitCode
buildDir = sDir & "\build"
stampPath = buildDir & "\.built"
If IsBuildStale() Then
    buildExitCode = oShell.Run("cmd /c cd /d """ & sDir & """ && bun run build:dev", 1, True)
    ' No stamp after a failed build, so the next launch tries again.
    If buildExitCode = 0 And fso.FolderExists(buildDir) Then
        fso.CreateTextFile(stampPath, True).Close
    ElseIf fso.FileExists(stampPath) Then
        fso.DeleteFile stampPath, True
    End If
End If
oShell.Run "bun run dev", 0, False

Function IsBuildStale()
    Dim builtAt, name, path
    IsBuildStale = True
    If Not fso.FileExists(stampPath) Then Exit Function
    builtAt = fso.GetFile(stampPath).DateLastModified
    For Each name In Array("electrobun.config.ts", "package.json", "bun.lock")
        path = sDir & "\" & name
        If fso.FileExists(path) Then
            If fso.GetFile(path).DateLastModified > builtAt Then Exit Function
        End If
    Next
    If fso.FolderExists(sDir & "\src") Then
        If HasFileNewerThan(fso.GetFolder(sDir & "\src"), builtAt) Then Exit Function
    End If
    IsBuildStale = False
End Function

Function HasFileNewerThan(folder, builtAt)
    Dim file, subFolder
    HasFileNewerThan = True
    For Each file In folder.Files
        If file.DateLastModified > builtAt Then Exit Function
    Next
    For Each subFolder In folder.SubFolders
        If HasFileNewerThan(subFolder, builtAt) Then Exit Function
    Next
    HasFileNewerThan = False
End Function
