# >>> pt-1-6 ProxyJump (generat per Terraform) >>>
Host bastion
    HostName ${bastion_ip}
    User ${ssh_user}
    IdentityFile ~/.ssh/bastion.pem
    IdentitiesOnly yes
    UserKnownHostsFile ~/.ssh/known_hosts_pt-1-6
    StrictHostKeyChecking accept-new

%{ for i, ip in private_ips ~}
Host private-${i + 1}
    HostName ${ip}
    User ${ssh_user}
    IdentityFile ~/.ssh/private-${i + 1}.pem
    IdentitiesOnly yes
    ProxyJump bastion
    UserKnownHostsFile ~/.ssh/known_hosts_pt-1-6
    StrictHostKeyChecking accept-new

%{ endfor ~}
# <<< pt-1-6 ProxyJump <<<
