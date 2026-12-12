#!/bin/bash
set -e
apt-get update
apt-get install -y bind9 dnsutils
cp /vagrant/files/dns/named.conf.local /etc/bind/
cp /vagrant/files/dns/db.* /etc/bind/
named-checkconf
systemctl restart named
