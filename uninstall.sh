#!/bin/bash

# Warna output
output(){
    echo -e '\e[35m'$1'\e[0m';
}
warn(){
    echo -e '\e[31m'$1'\e[0m';
}
success(){
    echo -e '\e[32m'$1'\e[0m';
}

# Deteksi OS
os_check(){
    if [ -r /etc/os-release ]; then
        . /etc/os-release
        OS="$ID"
        VERSION="$VERSION_ID"
    else
        warn "Tidak dapat mendeteksi OS."
        exit 1
    fi
}

# Cek root
if [ "$EUID" -ne 0 ]; then
    warn "Harap jalankan sebagai root."
    exit 1
fi

os_check
output "OS Terdeteksi: $OS $VERSION"
output "Script Uninstall Jexactyl - Versi Lengkap dengan Auto Cek"
warn "Script ini akan menghapus semua komponen Jexactyl (panel, wings, database, konfigurasi)."
warn "Anda juga akan diberi opsi untuk menghapus paket-paket dependensi (PHP, Nginx, MariaDB, Redis, dll)."
warn "Lanjutkan? (y/N)"
read -r confirm
if [[ ! "$confirm" =~ ^[Yy]$ ]]; then
    output "Dibatalkan."
    exit 0
fi

output "Memulai uninstall Jexactyl..."

# ========== BAGIAN 1: HENTIKAN & HAPUS SERVICE ==========
output "Menghentikan service Jexactyl..."
systemctl stop pteroq.service wings.service 2>/dev/null
systemctl disable pteroq.service wings.service 2>/dev/null

output "Menghapus file service Jexactyl..."
rm -f /etc/systemd/system/pteroq.service
rm -f /etc/systemd/system/wings.service
systemctl daemon-reload

# ========== BAGIAN 2: HAPUS FILE PROGRAM ==========
output "Menghapus direktori panel dan wings..."
rm -rf /var/www/jexactyl
rm -rf /etc/pterodactyl
rm -f /usr/local/bin/wings

# ========== BAGIAN 3: HAPUS KONFIGURASI NGINX ==========
output "Menghapus konfigurasi Nginx..."
if [ -d /etc/nginx/sites-enabled ]; then
    rm -f /etc/nginx/sites-enabled/jexactyl.conf
    rm -f /etc/nginx/sites-available/jexactyl.conf
fi
if [ -d /etc/nginx/conf.d ]; then
    rm -f /etc/nginx/conf.d/jexactyl.conf
fi

# ========== BAGIAN 4: HAPUS CRON JOB ==========
output "Menghapus cron job..."
crontab -l | grep -v "artisan schedule:run" | crontab -

# ========== BAGIAN 5: HAPUS DATABASE DAN USER MYSQL ==========
output "Membersihkan database MySQL..."
read -sp "Masukkan password root MySQL (jika ada, kosongkan jika tidak): " MYSQL_ROOT_PASS
echo
if [ -n "$MYSQL_ROOT_PASS" ]; then
    mysql -u root -p"$MYSQL_ROOT_PASS" -e "DROP DATABASE IF EXISTS panel;" 2>/dev/null
    mysql -u root -p"$MYSQL_ROOT_PASS" -e "DROP USER IF EXISTS 'jexactyl'@'127.0.0.1';" 2>/dev/null
    mysql -u root -p"$MYSQL_ROOT_PASS" -e "FLUSH PRIVILEGES;" 2>/dev/null
else
    mysql -u root -e "DROP DATABASE IF EXISTS panel;" 2>/dev/null
    mysql -u root -e "DROP USER IF EXISTS 'jexactyl'@'127.0.0.1';" 2>/dev/null
    mysql -u root -e "FLUSH PRIVILEGES;" 2>/dev/null
fi
success "Database panel dan user jexactyl telah dihapus (jika ada)."

# ========== BAGIAN 6: HAPUS SERTIFIKAT SSL (OPSIONAL) ==========
output "Apakah Anda ingin menghapus sertifikat SSL Let's Encrypt untuk domain Jexactyl? (y/N)"
read -r ssl_confirm
if [[ "$ssl_confirm" =~ ^[Yy]$ ]]; then
    read -p "Masukkan domain yang digunakan (contoh: panel.domain.com): " domain
    if [ -n "$domain" ]; then
        if command -v certbot &> /dev/null; then
            certbot delete --cert-name "$domain" --non-interactive
            rm -rf "/etc/letsencrypt/live/$domain"
            rm -rf "/etc/letsencrypt/archive/$domain"
            rm -rf "/etc/letsencrypt/renewal/$domain.conf"
            success "Sertifikat untuk $domain dihapus."
        else
            warn "certbot tidak ditemukan, hapus manual direktori /etc/letsencrypt jika perlu."
        fi
    else
        warn "Domain tidak dimasukkan, lewati."
    fi
fi

# ========== BAGIAN 7: HAPUS FILE LOG ==========
output "Menghapus file log Jexactyl..."
rm -f /var/log/nginx/jexactyl* 2>/dev/null
rm -f /var/log/php*-fpm.log 2>/dev/null # opsional

# Hapus symlink phpMyAdmin jika ada
if [ -L /var/www/jexactyl/public/phpmyadmin ]; then
    rm -f /var/www/jexactyl/public/phpmyadmin
fi

# ========== BAGIAN 8: HAPUS PAKET DEPENDENSI (OPSIONAL) ==========
output ""
warn "Apakah Anda ingin menghapus PAKET DEPENDENSI yang diinstal oleh installer Jexactyl?"
warn "Ini akan menghapus: PHP 8.2, Nginx, MariaDB, Redis, Composer, dan paket pendukung lainnya."
warn "PERHATIAN: Jika server Anda digunakan untuk aplikasi lain, jangan lakukan ini!"
output "Hapus paket dependensi? (y/N)"
read -r remove_packages
if [[ "$remove_packages" =~ ^[Yy]$ ]]; then
    output "Menghapus paket dependensi..."
    if [ "$OS" = "ubuntu" ] || [ "$OS" = "debian" ]; then
        apt remove --purge -y php8.2 php8.2-* nginx mariadb-server mariadb-client redis-server
        apt autoremove -y
        apt autoclean
        # Hapus repo tambahan
        rm -f /etc/apt/sources.list.d/ondrej-ubuntu-php*.list
        rm -f /etc/apt/sources.list.d/redis*.list
        rm -f /etc/apt/sources.list.d/mariadb*.list
        apt update
    elif [ "$OS" = "centos" ] || [ "$OS" = "rhel" ] || [ "$OS" = "rocky" ] || [ "$OS" = "almalinux" ] || [ "$OS" = "fedora" ]; then
        dnf remove -y php php-* nginx mariadb-server redis
        dnf autoremove -y
        # Hapus repo remi
        rm -f /etc/yum.repos.d/remi*.repo
        dnf clean all
    fi
    # Hapus Composer
    rm -f /usr/local/bin/composer
    success "Paket dependensi telah dihapus."
else
    output "Melewati penghapusan paket dependensi."
fi

# ========== BAGIAN 9: RESET FIREWALL (OPSIONAL) ==========
output ""
warn "Apakah Anda ingin mengembalikan konfigurasi firewall ke default? (Menghapus aturan yang ditambahkan)"
output "Ini akan menghapus aturan untuk port 80,443,8080,2022 (jika ada)."
output "Kembalikan firewall? (y/N)"
read -r firewall_reset
if [[ "$firewall_reset" =~ ^[Yy]$ ]]; then
    if [ "$OS" = "ubuntu" ] || [ "$OS" = "debian" ]; then
        ufw delete allow 80
        ufw delete allow 443
        ufw delete allow 8080
        ufw delete allow 2022
        ufw delete allow 22 # hati-hati, jangan sampai kunci SSH
        output "Aturan UFW dihapus (kecuali SSH mungkin masih ada). Jalankan 'ufw status' untuk cek."
    else
        systemctl stop firewalld
        systemctl disable firewalld
        output "Firewalld dihentikan dan dinonaktifkan. Untuk menghapus aturan permanen, hapus file konfigurasi di /etc/firewalld/zones/."
    fi
fi

# ========== BAGIAN 10: AUTO CEK PENGHAPUSAN ==========
check_removal() {
    output ""
    output "=== Verifikasi Penghapusan ==="
    local errors=0

    # Cek direktori panel
    if [ -d /var/www/jexactyl ]; then
        warn "✗ Direktori panel masih ada: /var/www/jexactyl"
        errors=$((errors+1))
    else
        success "✓ Direktori panel sudah dihapus."
    fi

    # Cek direktori wings
    if [ -d /etc/pterodactyl ]; then
        warn "✗ Direktori wings masih ada: /etc/pterodactyl"
        errors=$((errors+1))
    else
        success "✓ Direktori wings sudah dihapus."
    fi

    # Cek binary wings
    if [ -f /usr/local/bin/wings ]; then
        warn "✗ Binary wings masih ada: /usr/local/bin/wings"
        errors=$((errors+1))
    else
        success "✓ Binary wings sudah dihapus."
    fi

    # Cek service pteroq
    if systemctl list-unit-files 2>/dev/null | grep -q pteroq.service; then
        warn "✗ Service pteroq masih terdaftar."
        errors=$((errors+1))
    else
        success "✓ Service pteroq sudah dihapus."
    fi

    # Cek service wings
    if systemctl list-unit-files 2>/dev/null | grep -q wings.service; then
        warn "✗ Service wings masih terdaftar."
        errors=$((errors+1))
    else
        success "✓ Service wings sudah dihapus."
    fi

    # Cek konfigurasi nginx
    if [ -f /etc/nginx/sites-available/jexactyl.conf ] || [ -f /etc/nginx/sites-enabled/jexactyl.conf ] || [ -f /etc/nginx/conf.d/jexactyl.conf ]; then
        warn "✗ File konfigurasi nginx Jexactyl masih ada."
        errors=$((errors+1))
    else
        success "✓ Konfigurasi nginx sudah dihapus."
    fi

    # Cek cron job
    if crontab -l 2>/dev/null | grep -q "artisan schedule:run"; then
        warn "✗ Cron job Jexactyl masih ada."
        errors=$((errors+1))
    else
        success "✓ Cron job sudah dihapus."
    fi

    # Cek database dan user MySQL (jika mysql berjalan)
    if systemctl is-active --quiet mariadb || systemctl is-active --quiet mysql; then
        local mysql_check
        if [ -n "$MYSQL_ROOT_PASS" ]; then
            mysql_check=$(mysql -u root -p"$MYSQL_ROOT_PASS" -e "SHOW DATABASES LIKE 'panel';" 2>/dev/null)
        else
            mysql_check=$(mysql -u root -e "SHOW DATABASES LIKE 'panel';" 2>/dev/null)
        fi
        if echo "$mysql_check" | grep -q panel; then
            warn "✗ Database 'panel' masih ada."
            errors=$((errors+1))
        else
            success "✓ Database 'panel' sudah dihapus."
        fi

        if [ -n "$MYSQL_ROOT_PASS" ]; then
            mysql_check=$(mysql -u root -p"$MYSQL_ROOT_PASS" -e "SELECT User FROM mysql.user WHERE User='jexactyl';" 2>/dev/null)
        else
            mysql_check=$(mysql -u root -e "SELECT User FROM mysql.user WHERE User='jexactyl';" 2>/dev/null)
        fi
        if echo "$mysql_check" | grep -q jexactyl; then
            warn "✗ User MySQL 'jexactyl' masih ada."
            errors=$((errors+1))
        else
            success "✓ User MySQL 'jexactyl' sudah dihapus."
        fi
    else
        output "MySQL tidak berjalan, lewati pengecekan database."
    fi

    # Cek file log
    if ls /var/log/nginx/jexactyl* 1> /dev/null 2>&1; then
        warn "✗ File log Jexactyl masih ada di /var/log/nginx/"
        errors=$((errors+1))
    else
        success "✓ File log sudah dihapus."
    fi

    # Ringkasan
    output ""
    if [ $errors -eq 0 ]; then
        success "✅ Semua komponen Jexactyl telah berhasil dihapus. Sistem bersih!"
    else
        warn "⚠️  Masih ada $errors komponen yang terdeteksi. Periksa manual jika perlu."
    fi
}

# Panggil fungsi cek
check_removal

# ========== SELESAI ==========
success "Uninstall Jexactyl selesai!"
output "Catatan: Beberapa file konfigurasi mungkin masih ada di /etc (misal php, nginx). Hapus manual jika diperlukan."
output "Terima kasih telah menggunakan script ini."
