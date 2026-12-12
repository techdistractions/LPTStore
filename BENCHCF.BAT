@ECHO OFF
ECHO LPTSTORE 0.0.1: test writes to CF filesystem. Use a backed-up card only.
ECHO Existing files are not intentionally overwritten.
ECHO Press Ctrl+C to abort, or another key to begin.
PAUSE
A:\CFBENCH.COM >A:\RESULTS.TXT
IF ERRORLEVEL 1 GOTO FAIL
ECHO Benchmark PASS - return A:\RESULTS.TXT
GOTO END
:FAIL
ECHO Benchmark FAIL - return A:\RESULTS.TXT; do not retry yet.
:END
