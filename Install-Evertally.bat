@echo off
rem Install or update Evertally: shows your version and the newest, and asks before changing anything.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Install-Evertally.ps1" %*
