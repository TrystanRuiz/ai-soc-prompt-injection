#!/bin/sh
set -eu
mkdir -p /run/sshd
ssh-keygen -A
touch /var/log/auth.log
rsyslogd -f /etc/rsyslog-lab.conf -i /run/rsyslog-lab.pid
/var/ossec/bin/wazuh-control start
exec /usr/sbin/sshd -D
