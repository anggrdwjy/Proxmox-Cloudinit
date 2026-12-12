#!/bin/bash

TEMPLATE_ID=30000
SUBNET_BASE="10.13.4"
GATEWAY="10.13.4.254"
START_OCTET=11
END_OCTET=250

get_next_id() {
  local id=$(pvesh get /cluster/nextid)
  if [ "$id" -lt 30001 ]; then id=30001; fi
  while qm status $id >/dev/null 2>&1; do
    id=$((id+1))
  done
  echo $id
}

get_next_ip() {
  local used=$(for vmid in $(qm list | awk 'NR>1 {print $1}'); do
    qm config $vmid 2>/dev/null | grep -o "10\.13\.4\.[0-9]*"
  done)

  local existing_names=$(qm list | awk 'NR>1 {print $2}')

  for octet in $(seq $START_OCTET $END_OCTET); do
    local ip="${SUBNET_BASE}.${octet}"
    local name="labstack-${ip//./-}"
    if ! echo "$used" | grep -qx "$ip" && ! echo "$existing_names" | grep -qx "$name"; then
      echo "$ip"
      return
    fi
  done
  echo "No empty IP in subnet $SUBNET_BASE.$START_OCTET-$END_OCTET" >&2
  exit 1
}

clone_vm() {
  local VM_IP=$1

  if [ -z "$VM_IP" ]; then
    VM_IP=$(get_next_ip)
  fi

  local NEWID=$(get_next_id)
  local VM_NAME="srv-${VM_IP//./-}"

  echo "Clone $VM_NAME -> VMID $NEWID IP $VM_IP"

  qm clone $TEMPLATE_ID $NEWID --name $VM_NAME --full 1

  qm set $NEWID --ipconfig0 ip=${VM_IP}/24,gw=${GATEWAY}

  qm start $NEWID
  echo ""
  echo "VM $NEWID start, login: ssh ubuntu@$VM_IP"
  echo ""
}

clone_vm "$1"
