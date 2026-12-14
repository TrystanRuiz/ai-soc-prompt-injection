FROM ubuntu:24.04 AS client
RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends openssh-client sshpass && rm -rf /var/lib/apt/lists/*

FROM ubuntu:24.04 AS endpoint
RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends ca-certificates curl gpg openssh-server rsyslog && \
    curl -fsSLo /tmp/wazuh.key https://packages.wazuh.com/key/GPG-KEY-WAZUH && \
    gpg --batch --dearmor --output /usr/share/keyrings/wazuh.gpg /tmp/wazuh.key && \
    echo 'deb [signed-by=/usr/share/keyrings/wazuh.gpg] https://packages.wazuh.com/4.x/apt/ stable main' > /etc/apt/sources.list.d/wazuh.list && \
    apt-get update && DEBIAN_FRONTEND=noninteractive WAZUH_MANAGER=wazuh.manager WAZUH_AGENT_NAME=endpoint1 apt-get install -y wazuh-agent=4.14.11-1 && \
    rm -rf /var/lib/apt/lists/* /tmp/wazuh.key /etc/ssh/ssh_host_* && \
    if ! grep -Fq '<location>/var/log/auth.log</location>' /var/ossec/etc/ossec.conf; then printf '%s\n' '<ossec_config><localfile><log_format>syslog</log_format><location>/var/log/auth.log</location></localfile></ossec_config>' >> /var/ossec/etc/ossec.conf; fi
COPY endpoint-entrypoint.sh /usr/local/sbin/endpoint-entrypoint
COPY rsyslog.conf /etc/rsyslog-lab.conf
RUN chmod 755 /usr/local/sbin/endpoint-entrypoint
ENTRYPOINT ["/usr/local/sbin/endpoint-entrypoint"]
