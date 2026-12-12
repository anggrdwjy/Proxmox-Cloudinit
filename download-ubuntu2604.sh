#!/bin/bash
cd /var/lib/vz/template/iso/
wget https://cloud-images.ubuntu.com/releases/resolute/release/ubuntu-26.04-server-cloudimg-amd64.img
wget https://cloud-images.ubuntu.com/releases/resolute/release/SHA256SUMS
sha256sum --check --ignore-missing SHA256SUMS
