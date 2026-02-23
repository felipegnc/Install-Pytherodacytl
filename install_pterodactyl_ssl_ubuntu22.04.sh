#!/bin/bash

# pterodactyl_ssl_ubuntu22.04.sh - Instala e pré-configura o painel Pterodactyl e Wings com SSL no Ubuntu 22.04.
# Este script segue a documentação oficial do Pterodactyl e foi otimizado para Ubuntu 22.04.

# Autor: Manus AI

# Cores para output
GREEN='\[\033[0;32m\]'
RED='\[\033[0;31m\]'
NC='\[\033[0m\]' # No Color

# Função para exibir mensagens de sucesso
success_message() {
    echo -e "${GREEN}[SUCESSO]${NC} $1"
}

# Função para exibir mensagens de erro
error_message() {
    echo -e "${RED}[ERRO]${NC} $1"
    exit 1
}

# Verificar se o script está a ser executado como root
if [ "$EUID" -ne 0 ]; then
    error_message "Este script deve ser executado como root. Por favor, use 'sudo su' e execute o script novamente."
fi

# Definir DEBIAN_FRONTEND para evitar prompts interativos
export DEBIAN_FRONTEND=noninteractive

# Variáveis de configuração
DOMAIN=""
SKIP_SSL=false
INSTALL_PHPMYADMIN=false

# Função para obter o domínio do utilizador
get_domain() {
    while true; do
        read -p "Por favor, insira o domínio para o seu painel Pterodactyl (ex: panel.example.com): " DOMAIN
        if [[ -z "$DOMAIN" ]]; then
            echo "O domínio não pode estar vazio. Por favor, tente novamente."
            continue
        fi

        echo "A verificar o domínio $DOMAIN..."
        if host "$DOMAIN" >/dev/null 2>&1; then
            echo "O domínio $DOMAIN resolveu com sucesso."
            read -p "O domínio '$DOMAIN' está correto? (y/n): " confirm_domain
            if [[ "$confirm_domain" =~ ^[Yy]$ ]]; then
                break
            else
                echo "Por favor, insira o domínio correto."
            fi
        else
            echo "O domínio '$DOMAIN' não resolveu. Por favor, certifique-se de que os registos DNS estão configurados corretamente."
        fi
    done
}

# Instalar dependências básicas
install_base_dependencies() {
    success_message "A atualizar os pacotes do sistema..."
    apt update -y || error_message "Falha ao atualizar os pacotes do sistema."
    apt upgrade -y || error_message "Falha ao fazer upgrade dos pacotes do sistema."

    success_message "A instalar dependências básicas: software-properties-common, curl, apt-transport-https, ca-certificates, gnupg, git, unzip, tar, pwgen, dnsutils..."
    apt install -y software-properties-common curl apt-transport-https ca-certificates gnupg git unzip tar pwgen dnsutils || error_message "Falha ao instalar dependências básicas."
}

# Instalar PHP e extensões
install_php() {
    success_message "A adicionar o repositório PHP de Ondrej..."
    LC_ALL=C.UTF-8 add-apt-repository -y ppa:ondrej/php || error_message "Falha ao adicionar o repositório PHP."
    apt update -y || error_message "Falha ao atualizar os pacotes após adicionar o repositório PHP."

    success_message "A instalar PHP 8.3 e extensões necessárias..."
    apt install -y php8.3 php8.3-{common,cli,gd,mysql,mbstring,bcmath,xml,fpm,curl,zip} || error_message "Falha ao instalar PHP 8.3 e extensões."
}

# Instalar MariaDB
install_mariadb() {
    success_message "A instalar MariaDB Server..."
    apt install -y mariadb-server || error_message "Falha ao instalar MariaDB Server."

    success_message "A configurar MariaDB..."
    mysql_secure_installation_commands <<EOF



Y
Y
Y
Y
EOF
}

# Instalar Redis
install_redis() {
    success_message "A adicionar o repositório oficial do Redis..."
    curl -fsSL https://packages.redis.io/gpg | gpg --dearmor -o /usr/share/keyrings/redis-archive-keyring.gpg || error_message "Falha ao adicionar a chave GPG do Redis."
    echo "deb [signed-by=/usr/share/keyrings/redis-archive-keyring.gpg] https://packages.redis.io/deb $(lsb_release -cs) main" | tee /etc/apt/sources.list.d/redis.list || error_message "Falha ao adicionar o repositório Redis."
    apt update -y || error_message "Falha ao atualizar os pacotes após adicionar o repositório Redis."

    success_message "A instalar Redis Server..."
    apt install -y redis-server || error_message "Falha ao instalar Redis Server."
}

# Instalar Nginx
install_nginx() {
    success_message "A instalar Nginx..."
    apt install -y nginx || error_message "Falha ao instalar Nginx."
}

# Instalar Composer
install_composer() {
    success_message "A instalar Composer..."
    curl -sS https://getcomposer.org/installer | php -- --install-dir=/usr/local/bin --filename=composer || error_message "Falha ao instalar Composer."
}

# Configurar Nginx para Pterodactyl
configure_nginx() {
    success_message "A configurar Nginx para o Pterodactyl..."

    # Remover configuração Nginx padrão
    rm -f /etc/nginx/sites-enabled/default
    rm -f /etc/nginx/sites-available/default

    # Criar ficheiro de configuração Nginx para Pterodactyl
    cat <<EOF > /etc/nginx/sites-available/pterodactyl.conf
server {
    listen 80;
    server_name $DOMAIN;
    return 301 https://\$server_name\$request_uri;
}

server {
    listen 443 ssl http2;
    server_name $DOMAIN;

    root /var/www/pterodactyl/public;
    index index.php;

    access_log /var/log/nginx/pterodactyl.app-access.log;
    error_log  /var/log/nginx/pterodactyl.app-error.log error;

    client_max_body_size 100m;
    client_body_timeout 120s;

    sendfile off;

    ssl_certificate /etc/letsencrypt/live/$DOMAIN/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/$DOMAIN/privkey.pem;
    ssl_session_cache shared:SSL:10m;
    ssl_protocols TLSv1.2 TLSv1.3;
    ssl_ciphers "ECDHE-ECDSA-AES128-GCM-SHA256:ECDHE-RSA-AES128-GCM-SHA256:ECDHE-ECDSA-AES256-GCM-SHA384:ECDHE-RSA-AES256-GCM-SHA384:ECDHE-ECDSA-CHACHA20-POLY1305:ECDHE-RSA-CHACHA20-POLY1305:DHE-RSA-AES128-GCM-SHA256:DHE-RSA-AES256-GCM-SHA384";
    ssl_prefer_server_ciphers on;

    add_header X-Content-Type-Options nosniff;
    add_header X-XSS-Protection "1; mode=block";
    add_header X-Robots-Tag none;
    add_header Content-Security-Policy "frame-ancestors 'self'";
    add_header X-Frame-Options DENY;
    add_header Referrer-Policy same-origin;

    location / {
        try_files \$uri \$uri/ /index.php?\$query_string;
    }

    location ~ \.php$ {
        fastcgi_split_path_info ^(.+\.php)(/.+)$;
        fastcgi_pass unix:/run/php/php8.3-fpm.sock;
        fastcgi_index index.php;
        include fastcgi_params;
        fastcgi_param PHP_VALUE "upload_max_filesize = 100M \n post_max_size=100M";
        fastcgi_param SCRIPT_FILENAME \$document_root\$fastcgi_script_name;
        fastcgi_param HTTP_PROXY "";
        fastcgi_intercept_errors off;
        fastcgi_buffer_size 16k;
        fastcgi_buffers 4 16k;
        fastcgi_connect_timeout 300;
        fastcgi_send_timeout 300;
        fastcgi_read_timeout 300;
        include /etc/nginx/fastcgi_params;
    }

    location ~ /\.ht {
        deny all;
    }
}
EOF

    # Ativar a configuração do Nginx
    ln -s /etc/nginx/sites-available/pterodactyl.conf /etc/nginx/sites-enabled/pterodactyl.conf || error_message "Falha ao criar symlink para a configuração do Nginx."
    nginx -t || error_message "A configuração do Nginx contém erros. Por favor, verifique o ficheiro /etc/nginx/sites-available/pterodactyl.conf."
    systemctl restart nginx || error_message "Falha ao reiniciar o Nginx."
    systemctl enable nginx || error_message "Falha ao ativar o Nginx no arranque."
    success_message "Nginx configurado e reiniciado com sucesso."
}

# Gerar certificado SSL com Certbot
generate_ssl() {
    if [ "$SKIP_SSL" = true ]; then
        success_message "Geração de SSL ignorada conforme solicitado."
        return
    fi

    success_message "A instalar Certbot e python3-certbot-nginx..."
    apt install -y certbot python3-certbot-nginx || error_message "Falha ao instalar Certbot."

    success_message "A gerar certificado SSL para $DOMAIN com Certbot..."
    certbot --nginx --agree-tos --non-interactive --email admin@$DOMAIN -d $DOMAIN || error_message "Falha ao gerar certificado SSL com Certbot. Verifique os registos DNS e a configuração do Nginx."
    success_message "Certificado SSL gerado e configurado com sucesso."
}

# Gerar senhas
generate_passwords() {
    PW_PANEL=$(pwgen -s 16 1)
    PW_DATABASE=$(pwgen -s 16 1)
    DB_ADMIN=$(pwgen -s 24 1)

    echo "
URL do Painel: https://$DOMAIN
Utilizador do Painel: admin
Senha do Painel: $PW_PANEL

Utilizador MySQL: pterodactyl
Senha MySQL: $PW_DATABASE

Utilizador Admin MySQL: admin
Senha Admin MySQL: $DB_ADMIN
" | tee /root/pterodactyl_credentials.txt

    success_message "Credenciais geradas e guardadas em /root/pterodactyl_credentials.txt"
}

# Configurar base de dados
configure_database() {
    success_message "A configurar a base de dados MariaDB para o Pterodactyl..."

    # Obter senhas geradas
    PW_DATABASE=$(grep "Senha MySQL:" /root/pterodactyl_credentials.txt | awk '{print $3}')
    DB_ADMIN=$(grep "Senha Admin MySQL:" /root/pterodactyl_credentials.txt | awk '{print $4}')

    mysql -u root <<EOF
CREATE DATABASE panel;
CREATE USER IF NOT EXISTS 'pterodactyl'@'localhost' IDENTIFIED BY '$PW_DATABASE';
GRANT ALL PRIVILEGES ON panel.* TO 'pterodactyl'@'localhost';

CREATE USER IF NOT EXISTS 'admin'@'%' IDENTIFIED BY '$DB_ADMIN';
GRANT ALL PRIVILEGES ON *.* TO 'admin'@'%';
FLUSH PRIVILEGES;
EOF

    success_message "Base de dados MariaDB configurada com sucesso."
}

# Instalar Pterodactyl Panel
install_panel() {
    success_message "A instalar o Pterodactyl Panel..."

    mkdir -p /var/www/pterodactyl || error_message "Falha ao criar diretório /var/www/pterodactyl."
    cd /var/www/pterodactyl || error_message "Falha ao mudar para o diretório /var/www/pterodactyl."

    curl -Lo panel.tar.gz https://github.com/pterodactyl/panel/releases/latest/download/panel.tar.gz || error_message "Falha ao descarregar o Pterodactyl Panel."
    tar -xzvf panel.tar.gz || error_message "Falha ao extrair o Pterodactyl Panel."
    chmod -R 755 storage/* bootstrap/cache/ || error_message "Falha ao definir permissões para storage e cache."

    cp .env.example .env || error_message "Falha ao copiar .env.example para .env."
    composer install --no-dev --optimize-autoloader || error_message "Falha ao executar composer install."

    php artisan key:generate --force || error_message "Falha ao gerar chave da aplicação."

    # Obter senha do painel
    PW_PANEL=$(grep "Senha do Painel:" /root/pterodactyl_credentials.txt | awk '{print $3}')

    php artisan p:environment:setup -n \
        --author="admin@$DOMAIN" \
        --url="https://$DOMAIN" \
        --timezone="America/Sao_Paulo" \
        --cache="redis" \
        --session="redis" \
        --redis-host="127.0.0.1" \
        --redis-pass="" \
        --redis-port="6379" \
        --queue="redis" || error_message "Falha ao configurar o ambiente do Pterodactyl."

    php artisan p:environment:database -n \
        --host="127.0.0.1" \
        --port="3306" \
        --database="panel" \
        --username="pterodactyl" \
        --password="$PW_DATABASE" || error_message "Falha ao configurar a base de dados do Pterodactyl."

    php artisan migrate --seed --force || error_message "Falha ao executar migrações da base de dados."

    php artisan p:user:make -n \
        --email="admin@$DOMAIN" \
        --username="admin" \
        --name-first="Admin" \
        --name-last="User" \
        --password="$PW_PANEL" \
        --admin="1" || error_message "Falha ao criar utilizador administrador."

    chown -R www-data:www-data /var/www/pterodactyl/* || error_message "Falha ao definir permissões de diretório para o Pterodactyl."

    # Configurar cron job
    (crontab -l 2>/dev/null; echo "* * * * * php /var/www/pterodactyl/artisan schedule:run >> /dev/null 2>&1") | crontab - || error_message "Falha ao configurar cron job."

    # Configurar Pterodactyl Queue Worker
    cat <<EOF > /etc/systemd/system/pteroq.service
[Unit]
Description=Pterodactyl Queue Worker
After=redis-server.service

[Service]
User=www-data
Group=www-data
Restart=always
ExecStart=/usr/bin/php /var/www/pterodactyl/artisan queue:work --queue=default --sleep=3 --tries=3
PrivateTmp=true

[Install]
WantedBy=multi-user.target
EOF

    systemctl daemon-reload || error_message "Falha ao recarregar daemons do systemd."
    systemctl enable pteroq.service || error_message "Falha ao ativar pteroq.service."
    systemctl start pteroq.service || error_message "Falha ao iniciar pteroq.service."

    success_message "Pterodactyl Panel instalado e configurado com sucesso."
}

# Instalar Docker e Wings
install_wings() {
    success_message "A instalar Docker..."
    curl -sSL https://get.docker.com/ | CHANNEL=stable bash || error_message "Falha ao instalar Docker."
    systemctl enable --now docker || error_message "Falha ao ativar e iniciar Docker."

    success_message "A instalar Pterodactyl Wings..."
    mkdir -p /etc/pterodactyl || error_message "Falha ao criar diretório /etc/pterodactyl."
    curl -L -o /usr/local/bin/wings "https://github.com/pterodactyl/wings/releases/latest/download/wings_linux_$(if [[ "$(uname -m)" == "x86_64" ]]; then echo "amd64"; else echo "arm64"; fi)" || error_message "Falha ao descarregar Pterodactyl Wings."
    chmod u+x /usr/local/bin/wings || error_message "Falha ao definir permissões para Wings."

    # Configurar serviço systemd para Wings
    cat <<EOF > /etc/systemd/system/wings.service
[Unit]
Description=Pterodactyl Wings Daemon
After=docker.service
Requires=docker.service
PartOf=docker.service

[Service]
User=root
WorkingDirectory=/etc/pterodactyl
LimitNOFILE=4096
PIDFile=/var/run/wings/daemon.pid
ExecStart=/usr/local/bin/wings
Restart=on-failure
StartLimitInterval=180
StartLimitBurst=30
RestartSec=5s

[Install]
WantedBy=multi-user.target
EOF

    systemctl daemon-reload || error_message "Falha ao recarregar daemons do systemd para Wings."
    systemctl enable wings.service || error_message "Falha ao ativar wings.service."
    systemctl start wings.service || error_message "Falha ao iniciar wings.service."

    success_message "Pterodactyl Wings instalado e configurado com sucesso."
}

# Instalar phpMyAdmin (opcional)
install_phpmyadmin() {
    if [ "$INSTALL_PHPMYADMIN" = false ]; then
        success_message "Instalação do phpMyAdmin ignorada conforme solicitado."
        return
    fi

    success_message "A instalar phpMyAdmin..."
    cd /var/www/pterodactyl/public || error_message "Falha ao mudar para o diretório /var/www/pterodactyl/public."
    curl -o phpmyadmin.zip https://files.phpmyadmin.net/phpMyAdmin/5.2.1/phpMyAdmin-5.2.1-all-languages.zip || error_message "Falha ao descarregar phpMyAdmin."
    unzip phpmyadmin.zip || error_message "Falha ao extrair phpMyAdmin."
    mv phpMyAdmin-5.2.1-all-languages phpmyadmin || error_message "Falha ao mover diretório do phpMyAdmin."
    chown -R www-data:www-data phpmyadmin || error_message "Falha ao definir permissões para phpMyAdmin."
    rm phpmyadmin.zip || error_message "Falha ao remover ficheiro zip do phpMyAdmin."

    echo "phpMyAdmin: https://$DOMAIN/phpmyadmin" | tee -a /root/pterodactyl_credentials.txt
    success_message "phpMyAdmin instalado e configurado com sucesso. A URL foi adicionada a /root/pterodactyl_credentials.txt."
}

# Função principal de instalação
main() {
    echo -e "${GREEN}=====================================================${NC}"
    echo -e "${GREEN}  Script de Instalação Pterodactyl Panel e Wings   ${NC}"
    echo -e "${GREEN}        com SSL para Ubuntu 22.04                  ${NC}"
    echo -e "${GREEN}=====================================================${NC}"
    echo ""

    get_domain

    read -p "Deseja ignorar a geração de certificado SSL (útil se já tiver um ou usar Cloudflare)? (y/n): " skip_ssl_confirm
    if [[ "$skip_ssl_confirm" =~ ^[Yy]$ ]]; then
        SKIP_SSL=true
    fi

    read -p "Deseja instalar o phpMyAdmin? (y/n): " install_phpmyadmin_confirm
    if [[ "$install_phpmyadmin_confirm" =~ ^[Yy]$ ]]; then
        INSTALL_PHPMYADMIN=true
    fi

    install_base_dependencies
    install_php
    install_mariadb
    install_redis
    install_nginx
    install_composer
    generate_passwords
    configure_database
    install_panel
    configure_nginx
    generate_ssl
    install_wings
    install_phpmyadmin

    echo -e "\n${GREEN}=====================================================${NC}"
    echo -e "${GREEN}  Instalação do Pterodactyl concluída!              ${NC}"
    echo -e "${GREEN}=====================================================${NC}"
    echo "Por favor, verifique o ficheiro /root/pterodactyl_credentials.txt para as suas credenciais."
    echo "Aceda ao seu painel em: https://$DOMAIN"
    echo "Lembre-se de configurar o Node e as Allocations no painel Pterodactyl."
}

# Executar a função principal
main
