@echo off
path=%PATH%;%CD%\..\atasm

pushd freezer
atasm -r -olddbob.obj LDDBOB.M65
atasm -r -olddbol.obj LDDBOL.M65

atasm -gbank1.lst -dFREEZER2011 -dFREEZER2026 -r -f0 -obank1.rom BANK1.M65
if not %ERRORLEVEL%==0 goto ende

atasm -gbank2.lst -dFREEZER2011 -r -f0 -obank2.rom BANK2.M65
if not %ERRORLEVEL%==0 goto ende

atasm -gbank3.lst -dFREEZER2011 -r -f0 -obank3.rom BANK3.M65
if not %ERRORLEVEL%==0 goto ende

copy /b bank3.rom+bank1.rom+bank2.rom freezer.rom
copy /b bank1.rom+bank2.rom+bank3.rom+bank3.rom pico_freezer.rom

powershell.exe -File "C:\github\pico-freezer\src\pico-freezer\convert_c.ps1" -InputFile pico_freezer.rom -OutputFile "C:\github\pico-freezer\src\pico-freezer\freezer_rom.h" -ArrayName freezer_rom_data
powershell.exe -File "C:\github\pico-freezer\src\pico-freezer\convert_c.ps1" -InputFile ..\oldos.rom -OutputFile "C:\github\pico-freezer\src\pico-freezer\oldos_rom.h" -ArrayName oldos_rom_data

rem cd ..
rem atasm -r -osetbnk8.rom setbank.src
rem copy /b setbnk8.rom+oldos.rom setbank.rom
rem copy /b 16kblank.rom+8kblank.rom+freezer\freezer.rom+setbank.rom freezer.rom
rem copy /b freezer\freezer.rom+setbank.rom frz128.rom

rem atasm -oflash.com flash.src
rem atasm -opatch.com patch.src
:ende
popd
pause
