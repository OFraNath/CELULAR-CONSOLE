@echo off
REM ============================================================
REM CELULAR CONSOLE
REM Espelha a tela do celular no computador via ADB e Scrcpy,
REM por cabo USB ou pela rede, em tela cheia e com baixa latencia.
REM ============================================================
if /i "%~1"=="__CELULAR_CONSOLE_INTERNAL" goto :INTERNAL
start "CELULAR CONSOLE" "%ComSpec%" /k ""%~f0" __CELULAR_CONSOLE_INTERNAL"
exit /b

:INTERNAL
setlocal EnableExtensions EnableDelayedExpansion
title CELULAR CONSOLE
cd /d "%~dp0"
set "PATH=%~dp0scrcpy;%~dp0;%PATH%"

set "APP_NAME=CELULAR CONSOLE"
set "APP_VERSION=1.0"

REM Impede que o Windows apague a tela ou suspenda durante o uso.
set "PRESENTATION_MODE_ACTIVE=0"
call :PRESENTATION_MODE_START

set "PORT=5555"
set "BITRATE=10M"
set "MAXSIZE=1080"
set "FPS=60"
set "VIDEO_BUFFER=0"
set "IPFILE=%~dp0celular_console_ip.txt"
set "RECOVERY_TRIES=10"
set "RECOVERY_DELAY=2"
set "SC_FAIL=0"

where adb.exe >nul 2>&1
if errorlevel 1 goto :ADB_NOT_FOUND
where scrcpy.exe >nul 2>&1
if errorlevel 1 goto :SCRCPY_NOT_FOUND

:MAIN
cls
call :BANNER
set "TARGET="
set "USB="
set "USB_UNAUTH="
set "HINT="
set "SAVEDIP="
if exist "%IPFILE%" set /p "SAVEDIP="<"%IPFILE%"

call :ADB_READY
if errorlevel 1 goto :ADB_INIT_ERROR
echo   [1/5] Servico ADB ............ OK

call :FIND_NETWORK
if not defined TARGET if defined SAVEDIP call :TRY_SAVED_IP
if defined TARGET (
    call :SAVE_TARGET_IP
    echo   [2/5] Conexao de rede ........ OK  !TARGET!
    goto :RUN_SCRCPY
)
echo   [2/5] Conexao de rede ........ Nenhuma encontrada

:USB_POLL
call :FIND_USB
if defined USB goto :USB_OK
set "NEWHINT=none"
if defined USB_UNAUTH set "NEWHINT=unauth"
if not "!NEWHINT!"=="!HINT!" (
    set "HINT=!NEWHINT!"
    if "!NEWHINT!"=="unauth" (
        echo   [3/5] Celular via USB ........ Aguardando autorizacao
        echo         Toque em "Permitir" na tela do celular para autorizar a Depuracao USB.
        echo         Pressione S para sair.
    ) else (
        echo   [3/5] Celular via USB ........ Aguardando conexao
        echo         Conecte o cabo USB e ative a Depuracao USB no celular.
        echo         Pressione S para sair.
    )
)
choice /c RS /n /t 2 /d R >nul
if errorlevel 2 goto :END
goto :USB_POLL

:USB_OK
echo   [3/5] Celular via USB ........ OK

set "CAND_COUNT=0"
call :COLLECT_ADDR
if "!CAND_COUNT!"=="0" call :COLLECT_ROUTE
if "!CAND_COUNT!"=="0" (
    echo   [4/5] ADB pela rede .......... Falhou
    echo         Nao foi encontrado um endereco IP no celular.
    echo         Conecte o celular a uma rede Wi-Fi ou ative o ponto de acesso.
    goto :NET_FAIL
)

:USB_TCPIP
set "CAND_LIST="
for /l %%N in (1,1,!CAND_COUNT!) do set "CAND_LIST=!CAND_LIST! !CAND_IP_%%N!"
adb.exe -s "!USB!" tcpip %PORT% >nul 2>&1
if errorlevel 1 (
    echo   [4/5] ADB pela rede .......... Falhou
    echo         Nao foi possivel ativar o modo de rede no celular.
    echo         Verifique o cabo USB e a autorizacao de Depuracao USB.
    goto :NET_FAIL
)
timeout /t 3 /nobreak >nul
set "TARGET="
for /l %%N in (1,1,!CAND_COUNT!) do if not defined TARGET call :TRY_CANDIDATE %%N
if defined TARGET (
    call :SAVE_TARGET_IP
    echo   [4/5] ADB pela rede .......... OK  !TARGET!
    echo         Conexao sem fio estabelecida. Voce ja pode desconectar o cabo USB.
    goto :RUN_SCRCPY
)
echo   [4/5] ADB pela rede .......... Falhou
echo         Nao houve resposta dos enderecos:!CAND_LIST!
echo         O celular e o computador precisam estar na mesma rede.
echo         Dica: o ponto de acesso do celular costuma funcionar melhor.

:NET_FAIL
echo.
choice /c RMS /n /m "        [R] Tentar novamente   [M] Informar IP manualmente   [S] Sair: "
if errorlevel 3 goto :END
if errorlevel 2 goto :MANUAL_IP
goto :MAIN

:MANUAL_IP
set "PHONEIP="
set /p "PHONEIP=        Digite o IP do celular: "
if not defined PHONEIP goto :MAIN
set "CAND_COUNT=1"
set "CAND_IP_1=!PHONEIP!"
goto :USB_TCPIP

:RUN_SCRCPY
call :ADB_READY
if errorlevel 1 goto :AUTO_RECOVERY
set "CHECK_SERIAL=!TARGET!"
call :GET_DEVICE_STATE
if errorlevel 1 goto :AUTO_RECOVERY

echo   [5/5] Transmissao de tela .... Iniciando
scrcpy.exe -s "!TARGET!" --keyboard=uhid --mouse=uhid --video-codec=h264 --video-bit-rate=%BITRATE% --max-size=%MAXSIZE% --max-fps=%FPS% --video-buffer=%VIDEO_BUFFER% --no-audio --fullscreen
set "SCRCPY_EXIT=!ERRORLEVEL!"
if "!SCRCPY_EXIT!"=="0" goto :END

set /a SC_FAIL+=1
if !SC_FAIL! geq 5 (
    echo.
    echo   A transmissao falhou varias vezes ^(codigo !SCRCPY_EXIT!^).
    echo   Verifique as configuracoes de video e tente novamente.
    goto :FATAL
)
echo.
echo   A transmissao foi interrompida ^(codigo !SCRCPY_EXIT!^). Reconectando...

:AUTO_RECOVERY
if not defined SAVEDIP if defined TARGET for /f "tokens=1 delims=:" %%A in ("!TARGET!") do set "SAVEDIP=%%A"
if not defined SAVEDIP if exist "%IPFILE%" set /p "SAVEDIP="<"%IPFILE%"
if not defined SAVEDIP goto :MAIN
set "RECOVERY_COUNT=0"

:RECOVERY_LOOP
set "TARGET="
set /a RECOVERY_COUNT+=1
echo   Reconectando a !SAVEDIP! - tentativa !RECOVERY_COUNT! de %RECOVERY_TRIES%
call :ADB_READY
if not errorlevel 1 call :TRY_SAVED_IP
if defined TARGET goto :RUN_SCRCPY
if !RECOVERY_COUNT! geq %RECOVERY_TRIES% goto :RECOVERY_FAIL
timeout /t %RECOVERY_DELAY% /nobreak >nul
goto :RECOVERY_LOOP

:RECOVERY_FAIL
echo.
echo   Nao foi possivel reconectar. Reiniciando o assistente de conexao...
timeout /t 3 /nobreak >nul
goto :MAIN

:BANNER
echo ============================================================
echo   %APP_NAME%  v%APP_VERSION%
echo   Use o seu celular como console no computador
echo ============================================================
echo.
exit /b 0

:ADB_READY
adb.exe start-server >nul 2>&1
adb.exe devices >nul 2>&1
if not errorlevel 1 exit /b 0
adb.exe kill-server >nul 2>&1
timeout /t 1 /nobreak >nul
adb.exe start-server >nul 2>&1
adb.exe devices >nul 2>&1
if errorlevel 1 exit /b 1
exit /b 0

:TRY_SAVED_IP
set "TARGET="
if not defined SAVEDIP exit /b 1
set "CHECK_SERIAL=!SAVEDIP!:%PORT%"
call :GET_DEVICE_STATE
if not errorlevel 1 set "TARGET=!SAVEDIP!:%PORT%"
if defined TARGET exit /b 0

adb.exe reconnect offline >nul 2>&1
timeout /t 1 /nobreak >nul
call :GET_DEVICE_STATE
if not errorlevel 1 set "TARGET=!SAVEDIP!:%PORT%"
if defined TARGET exit /b 0

adb.exe disconnect "!SAVEDIP!:%PORT%" >nul 2>&1
adb.exe connect "!SAVEDIP!:%PORT%" >nul 2>&1
timeout /t 2 /nobreak >nul
call :GET_DEVICE_STATE
if not errorlevel 1 set "TARGET=!SAVEDIP!:%PORT%"
if defined TARGET exit /b 0
exit /b 1

:TRY_CANDIDATE
set "PHONEIP=!CAND_IP_%1!"
adb.exe connect "!PHONEIP!:%PORT%" >nul 2>&1
timeout /t 2 /nobreak >nul
set "CHECK_SERIAL=!PHONEIP!:%PORT%"
call :GET_DEVICE_STATE
if not errorlevel 1 set "TARGET=!PHONEIP!:%PORT%"
if defined TARGET exit /b 0
adb.exe connect "!PHONEIP!:%PORT%" >nul 2>&1
timeout /t 2 /nobreak >nul
call :GET_DEVICE_STATE
if not errorlevel 1 set "TARGET=!PHONEIP!:%PORT%"
exit /b 0

:GET_DEVICE_STATE
set "ADB_STATE="
for /f "delims=" %%S in ('adb.exe -s "!CHECK_SERIAL!" get-state 2^>nul') do set "ADB_STATE=%%S"
if /i "!ADB_STATE!"=="device" exit /b 0
exit /b 1

:SAVE_TARGET_IP
if not defined TARGET exit /b 0
for /f "tokens=1 delims=:" %%A in ("!TARGET!") do set "SAVEDIP=%%A"
if not defined SAVEDIP exit /b 0
>"%IPFILE%" echo(!SAVEDIP!
exit /b 0

:FIND_NETWORK
set "TARGET="
set "SERIAL="
for /f "tokens=1,2" %%A in ('adb.exe devices 2^>nul') do (
    set "SERIAL=%%A"
    if "%%B"=="device" (
        if not "!SERIAL::=!"=="!SERIAL!" (
            if not defined TARGET set "TARGET=%%A"
        )
    )
)
exit /b 0

:FIND_USB
set "USB="
set "USB_UNAUTH="
set "SERIAL="
for /f "tokens=1,2" %%A in ('adb.exe devices 2^>nul') do (
    set "SERIAL=%%A"
    if not "%%A"=="" (
        if "!SERIAL::=!"=="!SERIAL!" (
            if /i not "!SERIAL:~0,9!"=="emulator-" (
                if "%%B"=="device" if not defined USB set "USB=%%A"
                if "%%B"=="unauthorized" if not defined USB_UNAUTH set "USB_UNAUTH=%%A"
            )
        )
    )
)
exit /b 0

:COLLECT_ADDR
for /f "tokens=2,4 delims= " %%A in ('adb.exe -s "!USB!" exec-out ip -4 -o addr show 2^>nul') do (
    call :ADD_CANDIDATE "%%A" "%%B"
)
exit /b 0

:COLLECT_ROUTE
for /f "delims=" %%L in ('adb.exe -s "!USB!" exec-out ip route 2^>nul') do (
    set "R_IF="
    set "R_IP="
    set "PREV="
    for %%T in (%%L) do (
        if "!PREV!"=="dev" set "R_IF=%%T"
        if "!PREV!"=="src" set "R_IP=%%T"
        set "PREV=%%T"
    )
    if defined R_IF if defined R_IP call :ADD_CANDIDATE "!R_IF!" "!R_IP!"
)
exit /b 0

:ADD_CANDIDATE
set "C_IF=%~1"
set "C_IP="
for /f "delims=/" %%X in ("%~2") do set "C_IP=%%X"
if not defined C_IP exit /b 0
echo(!C_IP!| findstr /r "^[0-9][0-9]*\.[0-9][0-9]*\.[0-9][0-9]*\.[0-9][0-9]*$" >nul
if errorlevel 1 exit /b 0
echo(!C_IP!| findstr /r "^127\. ^169\.254\." >nul
if not errorlevel 1 exit /b 0
echo(!C_IF!| findstr /i /r "^lo$ ^rmnet ^ccmni ^dummy ^tun ^v4- ^ifb ^sit ^clat" >nul
if not errorlevel 1 exit /b 0
for /l %%N in (1,1,!CAND_COUNT!) do if "!CAND_IP_%%N!"=="!C_IP!" exit /b 0
if !CAND_COUNT! geq 9 exit /b 0
set /a CAND_COUNT+=1
set "CAND_IP_!CAND_COUNT!=!C_IP!"
exit /b 0

:PRESENTATION_MODE_START
if not exist "%SystemRoot%\System32\PresentationSettings.exe" exit /b 1
"%SystemRoot%\System32\PresentationSettings.exe" /start /silent >nul 2>&1
set "PRESENTATION_MODE_ACTIVE=1"
exit /b 0

:PRESENTATION_MODE_STOP
if not "%PRESENTATION_MODE_ACTIVE%"=="1" exit /b 0
if exist "%SystemRoot%\System32\PresentationSettings.exe" "%SystemRoot%\System32\PresentationSettings.exe" /stop /silent >nul 2>&1
set "PRESENTATION_MODE_ACTIVE=0"
exit /b 0

:ADB_NOT_FOUND
call :BANNER
echo   [ERRO] O arquivo adb.exe nao foi encontrado.
echo          Verifique se a pasta scrcpy esta ao lado deste arquivo e se esta completa.
goto :FATAL

:SCRCPY_NOT_FOUND
call :BANNER
echo   [ERRO] O arquivo scrcpy.exe nao foi encontrado.
echo          Verifique se a pasta scrcpy esta ao lado deste arquivo e se esta completa.
goto :FATAL

:ADB_INIT_ERROR
echo   [1/5] Servico ADB ............ Falhou
echo         Nao foi possivel iniciar o ADB. Feche outros programas que usem o ADB e tente novamente.
goto :FATAL

:FATAL
call :PRESENTATION_MODE_STOP
echo.
choice /c X /n /m "  Pressione X para fechar: "
endlocal
exit /b 1

:END
call :PRESENTATION_MODE_STOP
echo.
echo   %APP_NAME% encerrado.
timeout /t 2 /nobreak >nul
endlocal
exit /b 0
