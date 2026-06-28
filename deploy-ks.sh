#!/bin/bash
set -e

# Beginner-friendly deployment script for the KS app
# Replace the placeholders below before running:
#   <your-repo-url>
#   example.com

APP_DIR=/var/www/ks
DOMAIN=example.com
WWW_DOMAIN=www.example.com

# 1. Update system packages
sudo apt update
sudo apt upgrade -y

# 2. Install Node.js and Nginx
curl -fsSL https://deb.nodesource.com/setup_20.x | sudo -E bash -
sudo apt install -y nodejs nginx certbot python3-certbot-nginx

# 3. Install pm2 globally to keep the app running
sudo npm install -g pm2

# 4. Deploy the app
sudo mkdir -p "$APP_DIR"
sudo chown "$USER":"$USER" "$APP_DIR"
cd "$APP_DIR"

# If using git, clone your repo into this directory.
# If the code is already uploaded, remove the next line.
git clone <your-repo-url> .

npm install

# 5. Start the app with pm2
pm2 start server.js --name ks-app
pm2 save

# 6. Enable pm2 startup on reboot
pm2 startup systemd -u "$USER" --hp "$HOME"

# 7. Create Nginx reverse proxy configuration
sudo tee /etc/nginx/sites-available/ks > /dev/null <<'EOF'
server {
    listen 80;
    server_name $DOMAIN $WWW_DOMAIN;

    location / {
        proxy_pass http://127.0.0.1:3000;
        proxy_http_version 1.1;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
        proxy_buffering off;
    }

    location /ws {
        proxy_pass http://127.0.0.1:3000;
        proxy_http_version 1.1;
        proxy_set_header Upgrade $http_upgrade;
        proxy_set_header Connection "Upgrade";
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
    }
}
EOF

sudo ln -sf /etc/nginx/sites-available/ks /etc/nginx/sites-enabled/ks
sudo rm -f /etc/nginx/sites-enabled/default

# 8. Validate and reload Nginx
sudo nginx -t
sudo systemctl reload nginx

# 9. Obtain HTTPS certificate with Certbot
sudo certbot --nginx -d "$DOMAIN" -d "$WWW_DOMAIN" --non-interactive --agree-tos -m admin@$DOMAIN

echo "Deployment complete!"
echo "Open https://$DOMAIN/dashboard"
