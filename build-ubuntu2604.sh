#!/bin/bash

TEMPLATE_ID=30000
VMID=$TEMPLATE_ID

echo ""
echo "Build Template VMID $VMID..."
echo ""

if qm status $VMID >/dev/null 2>&1; then
  echo "VMID $VMID available, changes ID"
  exit 1
fi

qm create $VMID --name cloudinit-ubuntu2604 --memory 8192 --cores 4 --cpu host \
  --net0 virtio,bridge=vmbr0,firewall=1,tag=13 \
  --scsihw virtio-scsi-pci

qm set $VMID --scsi0 local:0,import-from=/var/lib/vz/template/iso/ubuntu-26.04-server-cloudimg-amd64.img
qm set $VMID --ide2 local:cloudinit
qm set $VMID --boot order=scsi0
qm set $VMID --agent enabled=1

qm disk resize $VMID scsi0 50G

qm set $VMID --ipconfig0 ip=10.13.4.1/24,gw=10.13.4.254

qm set $VMID --ciuser ubuntu
qm set $VMID --cipassword 'baseball123'
qm set $VMID --nameserver 1.1.1.1
qm set $VMID --searchdomain 1.1.1.1
qm template $VMID

echo ""
echo "Your Template VMID $VMID"
echo ""

qm config $VMID | grep -E "net0|net1|scsi0|ide2|ciuser|ipconfig"

echo ""
