@echo off
cls
echo ========================================================
echo FLIGHT BOOKING SYSTEM - LOAD TESTING SUITE (DOCKER)
echo ========================================================
echo.
echo Make sure your system is running via 'docker compose up'
echo.
echo Select the test you want to run:
echo 1. Normal Load Test (Browsing)
echo 2. Race Condition Test (Booking Attack)
echo 3. Stress Test (High Load)
echo.
set /p choice="Enter choice (1, 2, or 3): "

:: Remove any surrounding quotes from the user input just in case
set choice=%choice:"=%

if "%choice%"=="1" goto normal
if "%choice%"=="2" goto race
if "%choice%"=="3" goto stress

echo.
echo [ERROR] Invalid choice selected. Please try again.
goto end

:normal
echo.
echo Running Normal Load Test...
:: Added -f flag to force delete old reports
docker compose exec jmeter jmeter -n -f -t /plans/normal-load-test.jmx -l /logs/normal-docker.jtl -e -o /reports/normal-docker
echo.
echo Done! Report saved to: reports/normal-docker/index.html
goto end

:race
echo.
echo WARNING: Ensure you have RESET the database before running this!
echo (docker compose down -v  AND  docker compose up -d)
echo.
pause
echo Running Race Condition Test...
:: Added -f flag to force delete old reports
docker compose exec jmeter jmeter -n -f -t /plans/race-condition-test.jmx -l /logs/race-docker.jtl -e -o /reports/race-docker
echo.
echo Done! Report saved to: reports/race-docker/index.html
goto end

:stress
echo.
echo Running Stress Test (Extreme Load)...
:: Added -f flag to force delete old reports
docker compose exec jmeter jmeter -n -f -t /plans/stress-test.jmx -l /logs/stress-docker.jtl -e -o /reports/stress-docker
echo.
echo Done! Report saved to: reports/stress-docker/index.html
goto end

:end
pause