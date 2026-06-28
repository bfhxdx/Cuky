# PowerShell Deployment Script for KS App (Windows)
# Beginner-friendly deployment script for the KS app
# Replace the placeholders below before running:
#   <your-repo-url>
#   example.com
#
# Requirements: Run as Administrator, Chocolatey installed (https://chocolatey.org/install)

param(
    [string]$Domain = "example.com",
    [string]$RepoUrl = "<your-repo-url>"
)

# Check if running as Administrator
$isAdmin = [Security.Principal.WindowsIdentity]::GetCurrent().Groups -contains [Security.Principal.SecurityIdentifier]"S-1-5-32-544"
if (-not $isAdmin) {
    Write-Error "This script must be run as Administrator. Please re-run PowerShell as Administrator."
    exit 1
}

$AppDir = "C:\www\ks"
$WwwDomain = "www.$Domain"
$ErrorActionPreference = "Stop"

Write-Host "Starting KS App Deployment on Windows..." -ForegroundColor Green

# 1. Install Chocolatey if not already installed
Write-Host "`n1. Checking for Chocolatey..." -ForegroundColor Cyan
if (-not (Get-Command choco -ErrorAction SilentlyContinue)) {
    Write-Host "Installing Chocolatey..."
    Set-ExecutionPolicy Bypass -Scope Process -Force
    [System.Net.ServicePointManager]::SecurityProtocol = [System.Net.ServicePointManager]::SecurityProtocol -bor 3072
    iex ((New-Object System.Net.WebClient).DownloadString('https://community.chocolatey.org/install.ps1'))
} else {
    Write-Host "Chocolatey already installed" -ForegroundColor Green
}

# 2. Install Node.js and Nginx
Write-Host "`n2. Installing Node.js and Nginx..." -ForegroundColor Cyan
choco install -y nodejs nginx

# 3. Refresh environment variables
$env:Path = [System.Environment]::GetEnvironmentVariable("Path","Machine") + ";" + [System.Environment]::GetEnvironmentVariable("Path","User")

# 4. Install pm2 globally
Write-Host "`n3. Installing PM2 globally..." -ForegroundColor Cyan
npm install -g pm2

# 5. Create app directory
Write-Host "`n4. Creating application directory..." -ForegroundColor Cyan
if (-not (Test-Path $AppDir)) {
    New-Item -ItemType Directory -Path $AppDir -Force | Out-Null
}
Set-Location $AppDir

# 6. Clone repository (if not already present)
Write-Host "`n5. Deploying app code..." -ForegroundColor Cyan
if (-not (Test-Path "$AppDir\.git")) {
    if ($RepoUrl -eq "<your-repo-url>") {
        Write-Warning "Repository URL is not configured. Skipping git clone."
        Write-Host "Please manually clone your repository into: $AppDir" -ForegroundColor Yellow
    } else {
        git clone $RepoUrl .
    }
} else {
    Write-Host "Repository already exists, pulling latest changes..."
    git pull
}

# 7. Install npm dependencies
Write-Host "`n6. Installing npm dependencies..." -ForegroundColor Cyan
npm install

# 8. Stop existing pm2 app if running
Write-Host "`n7. Managing PM2 app..." -ForegroundColor Cyan
pm2 delete ks-app -s 2>$null || $null
pm2 start server.js --name ks-app
pm2 save

# 9. Enable pm2 as Windows service
Write-Host "`n8. Setting up PM2 as Windows Service..." -ForegroundColor Cyan
pm2 install pm2-windows-startup
pm2 start ks-app
pm2 save

# 10. Create Nginx reverse proxy configuration
Write-Host "`n9. Configuring Nginx reverse proxy..." -ForegroundColor Cyan
$nginxConfDir = "C:\tools\nginx\conf\sites-available"
$nginxSitesEnabledDir = "C:\tools\nginx\conf\sites-enabled"

# Create directories if they don't exist
@($nginxConfDir, $nginxSitesEnabledDir) | ForEach-Object {
    if (-not (Test-Path $_)) {
        New-Item -ItemType Directory -Path $_ -Force | Out-Null
    }
}

# Create Nginx configuration file
$nginxConfig = @"
server {
    listen 80;
    server_name $Domain $WwwDomain;

    location / {
        proxy_pass http://127.0.0.1:3000;
        proxy_http_version 1.1;
        proxy_set_header Host `$host;
        proxy_set_header X-Real-IP `$remote_addr;
        proxy_set_header X-Forwarded-For `$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto `$scheme;
        proxy_buffering off;
    }

    location /ws {
        proxy_pass http://127.0.0.1:3000;
        proxy_http_version 1.1;
        proxy_set_header Upgrade `$http_upgrade;
        proxy_set_header Connection "Upgrade";
        proxy_set_header Host `$host;
        proxy_set_header X-Real-IP `$remote_addr;
        proxy_set_header X-Forwarded-For `$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto `$scheme;
    }
}
"@

$nginxConfPath = "$nginxConfDir\ks.conf"
Set-Content -Path $nginxConfPath -Value $nginxConfig -Encoding ASCII
Write-Host "Nginx config created at: $nginxConfPath" -ForegroundColor Green

# Create symbolic link in sites-enabled
$enabledConfPath = "$nginxSitesEnabledDir\ks.conf"
if (Test-Path $enabledConfPath) {
    Remove-Item $enabledConfPath -Force
}
New-Item -ItemType SymbolicLink -Path $enabledConfPath -Target $nginxConfPath -Force | Out-Null

# 11. Test and reload Nginx
Write-Host "`n10. Testing and starting Nginx..." -ForegroundColor Cyan
$nginxExePath = "C:\tools\nginx\nginx.exe"
if (Test-Path $nginxExePath) {
    & $nginxExePath -t
    # Start Nginx service or restart if running
    $nginxProcess = Get-Process nginx -ErrorAction SilentlyContinue
    if ($nginxProcess) {
        & $nginxExePath -s reload
    } else {
        & $nginxExePath
    }
    Write-Host "Nginx started successfully" -ForegroundColor Green
} else {
    Write-Warning "Nginx executable not found. Please verify Nginx installation."
}

# 12. Setup SSL Certificate (Optional - requires manual steps)
Write-Host "`n11. SSL Certificate Setup (Optional)..." -ForegroundColor Cyan
Write-Host @"
To setup HTTPS with Let's Encrypt on Windows:

Option A - Using Certbot (recommended):
1. Install Certbot: choco install certbot -y
2. Run: certbot certonly --manual -d $Domain -d $WwwDomain
3. Update your Nginx config with SSL certificates

Option B - Using Let's Encrypt Windows client:
   Visit: https://github.com/PKISharp/win-acme

For now, HTTP is configured. Update the Nginx config later when SSL is ready.
"@ -ForegroundColor Yellow

# 13. Create firewall rules
Write-Host "`n12. Configuring Windows Firewall..." -ForegroundColor Cyan
New-NetFirewallRule -DisplayName "Allow HTTP" -Direction Inbound -LocalPort 80 -Protocol TCP -Action Allow -ErrorAction SilentlyContinue | Out-Null
New-NetFirewallRule -DisplayName "Allow HTTPS" -Direction Inbound -LocalPort 443 -Protocol TCP -Action Allow -ErrorAction SilentlyContinue | Out-Null
New-NetFirewallRule -DisplayName "Allow Node.js" -Direction Inbound -LocalPort 3000 -Protocol TCP -Action Allow -ErrorAction SilentlyContinue | Out-Null
Write-Host "Firewall rules added" -ForegroundColor Green

# 14. Deployment Summary
Write-Host "`n" + ("=" * 60) -ForegroundColor Green
Write-Host "DEPLOYMENT COMPLETE!" -ForegroundColor Green
Write-Host ("=" * 60) -ForegroundColor Green
Write-Host @"

Application deployed to: $AppDir

Next steps:
1. Update your domain DNS records to point to this server's IP address
2. For HTTPS setup, follow Option A or B above
3. Access your dashboard at: http://$Domain/dashboard
4. Monitor app with: pm2 monit

Useful commands:
  pm2 list              - Show running apps
  pm2 logs ks-app       - View app logs
  pm2 restart ks-app    - Restart the app
  pm2 stop ks-app       - Stop the app

Nginx commands:
  nginx -s reload       - Reload configuration
  nginx -s stop         - Stop Nginx
"@
Write-Host ("=" * 60) -ForegroundColor Green
