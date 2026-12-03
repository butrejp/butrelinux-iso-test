# syntax=docker/dockerfile:1

# This repository builds a derived live-media image
ARG BASE_IMAGE=ghcr.io/butrelinux/lts:latest
FROM ${BASE_IMAGE}

USER 0

RUN dnf -y install \
      dracut-live \
      grub2-efi-x64-cdboot \
      grub2-pc-modules \
      xorriso \
      isomd5sum \
      sudo \
      && dnf clean all \
      && rm -rf /var/cache/dnf

RUN set -eux; \
    found_kernel=0; \
    for module_dir in /usr/lib/modules/*; do \
      [ -f "${module_dir}/vmlinuz" ] || continue; \
      found_kernel=1; \
      kernel_version="${module_dir##*/}"; \
      DRACUT_NO_XATTR=1 dracut \
        --force \
        --zstd \
        --reproducible \
        --no-hostonly \
        --add "dmsquash-live dmsquash-live-autooverlay" \
        "${module_dir}/initramfs.img" \
        "${kernel_version}"; \
    done; \
    test "${found_kernel}" -eq 1


RUN set -eux; \
    test -s /boot/efi/EFI/centos/grubx64.efi; \
    test -s /boot/efi/EFI/centos/gcdx64.efi; \
    test -d /usr/lib/grub/i386-pc; \
    install -d -m 0755 /boot/efi/EFI/BOOT; \
    install -m 0644 \
      /boot/efi/EFI/centos/grubx64.efi \
      /boot/efi/EFI/BOOT/BOOTX64.EFI
    

# Basic live-session account and graphical boot. This is a temporary
# test-session configuration, not an installed-system account.
RUN set -eux; \
    id liveuser >/dev/null 2>&1 || \
      useradd --create-home --shell /bin/bash liveuser; \
    usermod -aG wheel liveuser; \
    usermod --home /var/home/liveuser liveuser; \
    install -d -o liveuser -g liveuser -m 0750 /var/home/liveuser; \
    chown -R liveuser:liveuser /var/home/liveuser; \
    passwd -d liveuser; \
    install -d -m 0755 /etc/sddm.conf.d; \
    printf '%s\n' \
      '[Autologin]' \
      'User=liveuser' \
      'Session=plasma.desktop' \
      'Relogin=false' \
      > /etc/sddm.conf.d/90-live.conf; \
    install -d -m 0755 /etc/sudoers.d; \
    printf '%s\n' 'liveuser ALL=(ALL) NOPASSWD: ALL' \
      > /etc/sudoers.d/90-liveuser; \
    chmod 0440 /etc/sudoers.d/90-liveuser; \
    systemctl enable sddm.service; \
    systemctl set-default graphical.target; \
    systemctl mask bootloader-update.service

# informational
RUN set -eux; \
    echo "=== Account ==="; \
    getent passwd liveuser; \
    id liveuser; \
    echo "=== Directory ownership ==="; \
    stat -c '%n uid=%u gid=%g mode=%a type=%F' \
      /var /var/home /var/home/liveuser; \
    echo "=== Home symlinks ==="; \
    ls -ld /home /home/liveuser; \
    readlink -f /home; \
    echo "=== SELinux contexts ==="; \
    ls -ldZ /var/home /var/home/liveuser; \
    echo "=== Access as liveuser ==="; \
    runuser -u liveuser -- sh -c \
      'id; test -x /var/home/liveuser; test -r /var/home/liveuser; test -w /var/home/liveuser; echo "Home access OK"'

COPY iso.yaml /usr/lib/bootc-image-builder/iso.yaml
