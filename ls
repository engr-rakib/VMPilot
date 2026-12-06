Script started on 2026-12-06 16:05:22+06:00 [TERM="xterm-256color" TTY="/dev/pts/7" COLUMNS="252" LINES="38"]
[?2004h]0;root@terraform: /opt/terraform-lab/projects/VMPilotroot@terraform:/opt/terraform-lab/projects/VMPilot# cd scripts/
[?2004l[?2004h]0;root@terraform: /opt/terraform-lab/projects/VMPilot/scriptsroot@terraform:/opt/terraform-lab/projects/VMPilot/scripts# ls
[?2004l[0m[01;32mbackup.sh[0m            [01;32mdeploy-sync.sh[0m  [01;32mdestroy.sh[0m          [01;34mlib[0m              [01;32mplatform-inventory.sh[0m  [01;32mprovision-template.sh[0m  [01;32mproxmox-setup.sh[0m  [01;32msops-encrypt.sh[0m       [01;32mvcenter-setup.sh[0m
[01;32mcreate-vm-config.sh[0m  [01;32mdeploy-vm.sh[0m    [01;32mgit-maintenance.sh[0m  [01;32mnext_free_ip.sh[0m  [01;32mplatform-setup.sh[0m      [01;32mproxmox-inventory.sh[0m   [01;32msops-decrypt.sh[0m   [01;32mvcenter-inventory.sh[0m
[?2004h]0;root@terraform: /opt/terraform-lab/projects/VMPilot/scriptsroot@terraform:/opt/terraform-lab/projects/VMPilot/scripts# ls -la
[?2004ltotal 472
drwxr-xr-x  3 root root  4096 Dec  6 15:32 [0m[01;34m.[0m
drwxr-xr-x 19 root root  4096 Dec  6 16:05 [01;34m..[0m
-rwxr-xr-x  1 root root 16903 Oct 18 11:02 [01;32mbackup.sh[0m
-rwxr-xr-x  1 root root 94562 Nov 24 10:26 [01;32mcreate-vm-config.sh[0m
-rwxr-xr-x  1 root root 12789 Oct 17 10:38 [01;32mdeploy-sync.sh[0m
-rwxr-xr-x  1 root root 60937 Dec  1 12:42 [01;32mdeploy-vm.sh[0m
-rwxr-xr-x  1 root root 16641 Nov 14 15:02 [01;32mdestroy.sh[0m
-rwxr-xr-x  1 root root  6150 Oct 18 11:17 [01;32mgit-maintenance.sh[0m
drwxr-xr-x  2 root root    85 Oct 10 09:17 [01;34mlib[0m
-rwxr-xr-x  1 root root 10045 Nov 21 18:07 [01;32mnext_free_ip.sh[0m
-rwxr-xr-x  1 root root   811 Dec  6 15:32 [01;32mplatform-inventory.sh[0m
-rwxr-xr-x  1 root root  1353 Dec  6 15:31 [01;32mplatform-setup.sh[0m
-rwxr-xr-x  1 root root  6597 Oct 10 06:02 [01;32mprovision-template.sh[0m
-rwxr-xr-x  1 root root  9430 Dec  6 15:31 [01;32mproxmox-inventory.sh[0m
-rwxr-xr-x  1 root root 57464 Dec  6 15:34 [01;32mproxmox-setup.sh[0m
-rwxr-xr-x  1 root root  6766 Nov 14 15:00 [01;32msops-decrypt.sh[0m
-rwxr-xr-x  1 root root  3476 Oct  6 13:46 [01;32msops-encrypt.sh[0m
-rwxr-xr-x  1 root root 43888 Nov 10 21:45 [01;32mvcenter-inventory.sh[0m
-rwxr-xr-x  1 root root 88979 Nov 25 12:12 [01;32mvcenter-setup.sh[0m
[?2004h]0;root@terraform: /opt/terraform-lab/projects/VMPilot/scriptsroot@terraform:/opt/terraform-lab/projects/VMPilot/scripts# ls -la[Kcd scripts/[3Popencode[5P/seopencode/opencode[1Popencodecd /opt/terraform-lab/projects/VMPilotopencode[K/opencode[1Popencode[5P/seopencodecd scripts/ls[K -la[Kls -la[Kcd scripts/[3Popencodecd scripts/ls[K -la[Kbash 
backup.sh              deploy-sync.sh         destroy.sh             lib/                   platform-inventory.sh  provision-template.sh  proxmox-setup.sh       sops-encrypt.sh        vcenter-setup.sh       
create-vm-config.sh    deploy-vm.sh           git-maintenance.sh     next_free_ip.sh        platform-setup.sh      proxmox-inventory.sh   sops-decrypt.sh        vcenter-inventory.sh   
]0;root@terraform: /opt/terraform-lab/projects/VMPilot/scriptsroot@terraform:/opt/terraform-lab/projects/VMPilot/scripts# bash platform-
platform-inventory.sh  platform-setup.sh      
]0;root@terraform: /opt/terraform-lab/projects/VMPilot/scriptsroot@terraform:/opt/terraform-lab/projects/VMPilot/scripts# bash platform-setup.sh 
[?2004lSelect platform setup:
  1) VMware vSphere
  2) Proxmox VE
Selection [1]: 2
[0;36m================================================================================[0m
[0;36m[1m  VMPilot[0m  -  Proxmox VE Automation
[0;32m[1m  (c) 2026 Rakibuzzaman (Engr. Rakib)[0m  -  Original author
  GitHub: https://github.com/engr-rakib   |   Web: https://engr-rakib.github.io/web
[0;36m================================================================================[0m
[1m  Proxmox Setup[0m
  ──────────────────────────────
  Proxmox server IP/FQDN (becomes dir name): prox

  Fill values — Enter keeps the [default] shown:

  Proxmox server IP/FQDN [prox]: 192.168.100.111
  PVE API port [8006]: 8006

  Auth method:
    1) Username + Password (user@realm, e.g. root@pam)
    2) API Token (id + secret)
  Select [password]: 1
  Proxmox user (user@realm) [<required>]: root
  Password (Enter to keep current): 
  Display label for WebUI [prox]: prox
[32m✓[0m Label 'prox' saved for 192.168.100.111 (WebUI shows this)
[36m::[0m Proxmox API connected — auto-discovering cluster inventory
[36m::[0m Datacenter: pve (auto — cluster identity)

  ────────────────────────────────────────────
  DATACENTER: pve
    Cluster   : pve
    Templates : —
    Storage   : local local-lvm
    Networks  : vmbr0
    Nodes     : pv1
    Version   : 9.1 9.1.1
  ────────────────────────────────────────────

  --- Network identity (operator input) ---
  Domain: waltonbd.com
  DNS servers, comma: 192.168.119.169
[36m::[0m   network auto (gw=192.168.100.1 nm=24 base=?) — per-subnet at VM-create
  Base IP (required — no pool defined): 192.168.11 00.114

  ──────────────────────────────────────────────
  Summary for Proxmox entry: [1mpve_prox[0m
    server        = 192.168.100.111:8006
    auth mode     = password
    user          = root
    password      = **** (set)
    datacenter    = pve
    clusters      = [pve]
    templates     = []
    storage       = [local local-lvm]  (auto-discovered at VM create)
    networks      = [vmbr0]  (auto-discovered at VM create)
    domain        = waltonbd.com
    gateway       = 192.168.100.1
    netmask       = 24
    dns_servers   = [192.168.119.169]
    base_ip       = 192.168.100.114
  ──────────────────────────────────────────────
  Save? (y=confirm / Enter or n=abort) [N]: y
[36m::[0m Refreshing node-wise hosts block from live PVE API…
[32m✓[0m hosts{} refreshed (1 node(s))
[36m::[0m Created secure/prox/pve_prox/dev/user-groups.tfvars (edit for per-env user group policy)
[36m::[0m Created secure/prox/pve_prox/prod/user-groups.tfvars (edit for per-env user group policy)
[36m::[0m Created secure/prox/pve_prox/staging/user-groups.tfvars (edit for per-env user group policy)
[36m::[0m Created secure/prox/pve_prox/vm-defaults.conf (edit for per-vCenter VM defaults)
[32m✓[0m Created deploy/prox/pve_prox/{dev,prod,staging} and secure/... (override dirs)
[32m✓[0m Encrypted: secure/prox/credentials.tfvars (shared by all targets of this platform)
[32m✓[0m Copied plaintext (readable): secure/prox/pve_prox/vcenter.tfvars

[32m✓[0m Proxmox secrets saved for 'pve_prox'.
  Verify: bash scripts/sops-decrypt.sh pve_prox dev --clean
  Deploy: bash scripts/deploy-vm.sh pve_prox <env> <vm-name>
  Add VMs: bash scripts/create-vm-config.sh pve_prox <env> <vm-name>
[?2004h]0;root@terraform: /opt/terraform-lab/projects/VMPilot/scriptsroot@terraform:/opt/terraform-lab/projects/VMPilot/scripts# 
[?2004l[?2004h]0;root@terraform: /opt/terraform-lab/projects/VMPilot/scriptsroot@terraform:/opt/terraform-lab/projects/VMPilot/scripts# 
[?2004l[?2004h]0;root@terraform: /opt/terraform-lab/projects/VMPilot/scriptsroot@terraform:/opt/terraform-lab/projects/VMPilot/scripts# 
[?2004l[?2004h]0;root@terraform: /opt/terraform-lab/projects/VMPilot/scriptsroot@terraform:/opt/terraform-lab/projects/VMPilot/scripts# 
[?2004l[?2004h]0;root@terraform: /opt/terraform-lab/projects/VMPilot/scriptsroot@terraform:/opt/terraform-lab/projects/VMPilot/scripts# 
[?2004l[?2004h]0;root@terraform: /opt/terraform-lab/projects/VMPilot/scriptsroot@terraform:/opt/terraform-lab/projects/VMPilot/scripts# 
[?2004l[?2004h]0;root@terraform: /opt/terraform-lab/projects/VMPilot/scriptsroot@terraform:/opt/terraform-lab/projects/VMPilot/scripts# 
[?2004l[?2004h]0;root@terraform: /opt/terraform-lab/projects/VMPilot/scriptsroot@terraform:/opt/terraform-lab/projects/VMPilot/scripts# 
[?2004l[?2004h]0;root@terraform: /opt/terraform-lab/projects/VMPilot/scriptsroot@terraform:/opt/terraform-lab/projects/VMPilot/scripts# 
[?2004l[?2004h]0;root@terraform: /opt/terraform-lab/projects/VMPilot/scriptsroot@terraform:/opt/terraform-lab/projects/VMPilot/scripts# 
[?2004l[?2004h]0;root@terraform: /opt/terraform-lab/projects/VMPilot/scriptsroot@terraform:/opt/terraform-lab/projects/VMPilot/scripts# 
[?2004l[?2004h]0;root@terraform: /opt/terraform-lab/projects/VMPilot/scriptsroot@terraform:/opt/terraform-lab/projects/VMPilot/scripts# 
[?2004l[?2004h]0;root@terraform: /opt/terraform-lab/projects/VMPilot/scriptsroot@terraform:/opt/terraform-lab/projects/VMPilot/scripts# 
[?2004l[?2004h]0;root@terraform: /opt/terraform-lab/projects/VMPilot/scriptsroot@terraform:/opt/terraform-lab/projects/VMPilot/scripts# 
[?2004l[?2004h]0;root@terraform: /opt/terraform-lab/projects/VMPilot/scriptsroot@terraform:/opt/terraform-lab/projects/VMPilot/scripts# 
[?2004l[?2004h]0;root@terraform: /opt/terraform-lab/projects/VMPilot/scriptsroot@terraform:/opt/terraform-lab/projects/VMPilot/scripts# 
[?2004l[?2004h]0;root@terraform: /opt/terraform-lab/projects/VMPilot/scriptsroot@terraform:/opt/terraform-lab/projects/VMPilot/scripts# 
[?2004l[?2004h]0;root@terraform: /opt/terraform-lab/projects/VMPilot/scriptsroot@terraform:/opt/terraform-lab/projects/VMPilot/scripts# 
[?2004l[?2004h]0;root@terraform: /opt/terraform-lab/projects/VMPilot/scriptsroot@terraform:/opt/terraform-lab/projects/VMPilot/scripts# 
[?2004l[?2004h]0;root@terraform: /opt/terraform-lab/projects/VMPilot/scriptsroot@terraform:/opt/terraform-lab/projects/VMPilot/scripts# 
[?2004l[?2004h]0;root@terraform: /opt/terraform-lab/projects/VMPilot/scriptsroot@terraform:/opt/terraform-lab/projects/VMPilot/scripts# 
[?2004l[?2004h]0;root@terraform: /opt/terraform-lab/projects/VMPilot/scriptsroot@terraform:/opt/terraform-lab/projects/VMPilot/scripts# [7mdocker ps --format '{{.Names}}' | grep -i vmpilot | xargs -I{} docker logs --tail 40 {}[27m[C[C[C[C[C[C[C[C[C[C[C[C[C[C[C[C[C[C[C[C[C[C[C[C[C[C[C[C[C[C[C[C[C[C[C[C[C[C[C[C[C[C[C[C[C[C[C[C[C[C[C[C[C[C[C[C[C[C[C[Cdocker ps --format '{{.Names}}' | grep -i vmpilot | xargs -I{} docker logs --tail 40 {}
[?2004l[vmpilot-webui] scheduler job dispatch failed: jobQueue is not defined
[vmpilot-webui] log retention purge: {"job_logs":{"removed":0,"bytes":0},"cache":{"removed":0,"bytes":0},"events_removed":17,"mail_log_removed":0,"samples_removed":5421,"agent_analyses_removed":0,"agent_cases_removed":0,"agent_logs":{"removed":0,"bytes":0},"agent_expired":0}
[vmpilot-webui] log retention purge: {"job_logs":{"removed":0,"bytes":0},"cache":{"removed":0,"bytes":0},"events_removed":16,"mail_log_removed":0,"samples_removed":3822,"agent_analyses_removed":0,"agent_cases_removed":0,"agent_logs":{"removed":0,"bytes":0},"agent_expired":0}
[vmpilot-webui] log retention purge: {"job_logs":{"removed":0,"bytes":0},"cache":{"removed":0,"bytes":0},"events_removed":25,"mail_log_removed":0,"samples_removed":2574,"agent_analyses_removed":0,"agent_cases_removed":0,"agent_logs":{"removed":0,"bytes":0},"agent_expired":0}
[vmpilot-webui] log retention purge: {"job_logs":{"removed":0,"bytes":0},"cache":{"removed":0,"bytes":0},"events_removed":21,"mail_log_removed":0,"samples_removed":5148,"agent_analyses_removed":0,"agent_cases_removed":0,"agent_logs":{"removed":0,"bytes":0},"agent_expired":0}
[vmpilot-webui] log retention purge: {"job_logs":{"removed":0,"bytes":0},"cache":{"removed":0,"bytes":0},"events_removed":24,"mail_log_removed":0,"samples_removed":4407,"agent_analyses_removed":1,"agent_cases_removed":0,"agent_logs":{"removed":0,"bytes":0},"agent_expired":0}
[vmpilot-webui] log retention purge: {"job_logs":{"removed":0,"bytes":0},"cache":{"removed":0,"bytes":0},"events_removed":18,"mail_log_removed":0,"samples_removed":2340,"agent_analyses_removed":0,"agent_cases_removed":0,"agent_logs":{"removed":0,"bytes":0},"agent_expired":0}
[vmpilot-webui] bdr triggering scheduled incremental backup
[vmpilot-webui] scheduler job dispatch failed: jobQueue is not defined
[vmpilot-webui] log retention purge: {"job_logs":{"removed":0,"bytes":0},"cache":{"removed":0,"bytes":0},"events_removed":20,"mail_log_removed":0,"samples_removed":6084,"agent_analyses_removed":0,"agent_cases_removed":0,"agent_logs":{"removed":0,"bytes":0},"agent_expired":0}
[vmpilot-webui] log retention purge: {"job_logs":{"removed":0,"bytes":0},"cache":{"removed":0,"bytes":0},"events_removed":7,"mail_log_removed":0,"samples_removed":4173,"agent_analyses_removed":0,"agent_cases_removed":0,"agent_logs":{"removed":0,"bytes":0},"agent_expired":0}
[alerts] digest sent: 1 warning/info alert(s)
[vmpilot-webui] log retention purge: {"job_logs":{"removed":0,"bytes":0},"cache":{"removed":0,"bytes":0},"events_removed":0,"mail_log_removed":0,"samples_removed":2340,"agent_analyses_removed":0,"agent_cases_removed":0,"agent_logs":{"removed":0,"bytes":0},"agent_expired":0}
[vmpilot-webui] log retention purge: {"job_logs":{"removed":0,"bytes":0},"cache":{"removed":0,"bytes":0},"events_removed":0,"mail_log_removed":0,"samples_removed":2340,"agent_analyses_removed":0,"agent_cases_removed":0,"agent_logs":{"removed":0,"bytes":0},"agent_expired":0}
[vmpilot-webui] log retention purge: {"job_logs":{"removed":0,"bytes":0},"cache":{"removed":0,"bytes":0},"events_removed":0,"mail_log_removed":0,"samples_removed":2338,"agent_analyses_removed":0,"agent_cases_removed":0,"agent_logs":{"removed":0,"bytes":0},"agent_expired":0}
[vmpilot-webui] log retention purge: {"job_logs":{"removed":0,"bytes":0},"cache":{"removed":0,"bytes":0},"events_removed":1,"mail_log_removed":0,"samples_removed":2830,"agent_analyses_removed":0,"agent_cases_removed":0,"agent_logs":{"removed":0,"bytes":0},"agent_expired":0}
[vmpilot-webui] bdr triggering scheduled incremental backup
[vmpilot-webui] scheduler job dispatch failed: jobQueue is not defined
[vmpilot-webui] log retention purge: {"job_logs":{"removed":1,"bytes":679},"cache":{"removed":0,"bytes":0},"events_removed":10,"mail_log_removed":0,"samples_removed":4730,"agent_analyses_removed":0,"agent_cases_removed":0,"agent_logs":{"removed":0,"bytes":0},"agent_expired":0}
[vmpilot-webui] log retention purge: {"job_logs":{"removed":0,"bytes":0},"cache":{"removed":0,"bytes":0},"events_removed":11,"mail_log_removed":0,"samples_removed":5815,"agent_analyses_removed":0,"agent_cases_removed":0,"agent_logs":{"removed":0,"bytes":0},"agent_expired":0}
[vmpilot-webui] log retention purge: {"job_logs":{"removed":0,"bytes":0},"cache":{"removed":0,"bytes":0},"events_removed":6,"mail_log_removed":0,"samples_removed":5430,"agent_analyses_removed":0,"agent_cases_removed":0,"agent_logs":{"removed":0,"bytes":0},"agent_expired":0}
[vmpilot-webui] log retention purge: {"job_logs":{"removed":0,"bytes":0},"cache":{"removed":0,"bytes":0},"events_removed":0,"mail_log_removed":0,"samples_removed":2340,"agent_analyses_removed":0,"agent_cases_removed":0,"agent_logs":{"removed":0,"bytes":0},"agent_expired":0}
[vmpilot-webui] log retention purge: {"job_logs":{"removed":0,"bytes":0},"cache":{"removed":0,"bytes":0},"events_removed":0,"mail_log_removed":0,"samples_removed":2340,"agent_analyses_removed":0,"agent_cases_removed":0,"agent_logs":{"removed":0,"bytes":0},"agent_expired":0}
[vmpilot-webui] log retention purge: {"job_logs":{"removed":0,"bytes":0},"cache":{"removed":0,"bytes":0},"events_removed":0,"mail_log_removed":0,"samples_removed":2340,"agent_analyses_removed":0,"agent_cases_removed":0,"agent_logs":{"removed":0,"bytes":0},"agent_expired":0}
[alerts] digest sent: 1 warning/info alert(s)
[vmpilot-webui] bdr triggering scheduled incremental backup
[vmpilot-webui] scheduler job dispatch failed: jobQueue is not defined
[vmpilot-webui] log retention purge: {"job_logs":{"removed":0,"bytes":0},"cache":{"removed":0,"bytes":0},"events_removed":1,"mail_log_removed":0,"samples_removed":2340,"agent_analyses_removed":0,"agent_cases_removed":0,"agent_logs":{"removed":0,"bytes":0},"agent_expired":0}
[alerts] digest sent: 1 warning/info alert(s)
[vmpilot-webui] log retention purge: {"job_logs":{"removed":0,"bytes":0},"cache":{"removed":0,"bytes":0},"events_removed":0,"mail_log_removed":0,"samples_removed":2340,"agent_analyses_removed":0,"agent_cases_removed":0,"agent_logs":{"removed":0,"bytes":0},"agent_expired":0}
[vmpilot-webui] log retention purge: {"job_logs":{"removed":0,"bytes":0},"cache":{"removed":0,"bytes":0},"events_removed":0,"mail_log_removed":0,"samples_removed":2340,"agent_analyses_removed":0,"agent_cases_removed":0,"agent_logs":{"removed":0,"bytes":0},"agent_expired":0}
[vmpilot-webui] log retention purge: {"job_logs":{"removed":0,"bytes":0},"cache":{"removed":0,"bytes":0},"events_removed":0,"mail_log_removed":0,"samples_removed":3744,"agent_analyses_removed":0,"agent_cases_removed":0,"agent_logs":{"removed":0,"bytes":0},"agent_expired":0}
[vmpilot-webui] log retention purge: {"job_logs":{"removed":0,"bytes":0},"cache":{"removed":0,"bytes":0},"events_removed":0,"mail_log_removed":0,"samples_removed":5031,"agent_analyses_removed":0,"agent_cases_removed":0,"agent_logs":{"removed":0,"bytes":0},"agent_expired":0}
[vmpilot-webui] log retention purge: {"job_logs":{"removed":0,"bytes":0},"cache":{"removed":0,"bytes":0},"events_removed":4,"mail_log_removed":0,"samples_removed":2964,"agent_analyses_removed":0,"agent_cases_removed":0,"agent_logs":{"removed":0,"bytes":0},"agent_expired":0}
[vmpilot-webui] bdr triggering scheduled incremental backup
[vmpilot-webui] scheduler job dispatch failed: jobQueue is not defined
[vmpilot-webui] log retention purge: {"job_logs":{"removed":0,"bytes":0},"cache":{"removed":0,"bytes":0},"events_removed":2,"mail_log_removed":0,"samples_removed":5460,"agent_analyses_removed":0,"agent_cases_removed":0,"agent_logs":{"removed":0,"bytes":0},"agent_expired":0}
[vmpilot-webui] log retention purge: {"job_logs":{"removed":4,"bytes":4316},"cache":{"removed":0,"bytes":0},"events_removed":13,"mail_log_removed":0,"samples_removed":3120,"agent_analyses_removed":0,"agent_cases_removed":0,"agent_logs":{"removed":0,"bytes":0},"agent_expired":0}
[vmpilot-webui] log retention purge: {"job_logs":{"removed":0,"bytes":0},"cache":{"removed":0,"bytes":0},"events_removed":18,"mail_log_removed":0,"samples_removed":3198,"agent_analyses_removed":0,"agent_cases_removed":0,"agent_logs":{"removed":0,"bytes":0},"agent_expired":0}
[vmpilot-webui] log retention purge: {"job_logs":{"removed":0,"bytes":0},"cache":{"removed":0,"bytes":0},"events_removed":2,"mail_log_removed":0,"samples_removed":2340,"agent_analyses_removed":0,"agent_cases_removed":0,"agent_logs":{"removed":0,"bytes":0},"agent_expired":0}
192.168.1.168 - - [06/Dec/2026:10:35:38 +0000] "GET /js/components.js HTTP/2.0" 200 1206 "-" "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/158.0.0.0 Safari/537.36 Edg/158.0.0.0" "-"
192.168.1.168 - - [06/Dec/2026:10:35:38 +0000] "GET /js/nav-history.js HTTP/2.0" 200 656 "-" "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/158.0.0.0 Safari/537.36 Edg/158.0.0.0" "-"
192.168.1.168 - - [06/Dec/2026:10:35:38 +0000] "GET /js/views/JobDetail.js HTTP/2.0" 200 1712 "-" "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/158.0.0.0 Safari/537.36 Edg/158.0.0.0" "-"
192.168.1.168 - - [06/Dec/2026:10:35:38 +0000] "GET /js/views/AgentTaskPanel.js HTTP/2.0" 200 1198 "-" "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/158.0.0.0 Safari/537.36 Edg/158.0.0.0" "-"
192.168.1.168 - - [06/Dec/2026:10:35:38 +0000] "GET /js/views/ActivityRow.js HTTP/2.0" 200 4315 "-" "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/158.0.0.0 Safari/537.36 Edg/158.0.0.0" "-"
192.168.1.168 - - [06/Dec/2026:10:35:38 +0000] "GET /js/trends.js HTTP/2.0" 200 6548 "-" "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/158.0.0.0 Safari/537.36 Edg/158.0.0.0" "-"
192.168.1.168 - - [06/Dec/2026:10:35:38 +0000] "GET /js/alerts-util.js HTTP/2.0" 200 7511 "-" "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/158.0.0.0 Safari/537.36 Edg/158.0.0.0" "-"
192.168.1.168 - - [06/Dec/2026:10:35:38 +0000] "GET /js/event-groups.js HTTP/2.0" 200 1841 "-" "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/158.0.0.0 Safari/537.36 Edg/158.0.0.0" "-"
192.168.1.168 - - [06/Dec/2026:10:35:38 +0000] "GET /js/views/RadarScanner.js HTTP/2.0" 200 3418 "-" "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/158.0.0.0 Safari/537.36 Edg/158.0.0.0" "-"
192.168.1.168 - - [06/Dec/2026:10:35:38 +0000] "GET /js/views/ExpandConsole.js HTTP/2.0" 200 803 "-" "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/158.0.0.0 Safari/537.36 Edg/158.0.0.0" "-"
192.168.1.168 - - [06/Dec/2026:10:35:38 +0000] "GET /js/xlsx.js HTTP/2.0" 200 3275 "-" "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/158.0.0.0 Safari/537.36 Edg/158.0.0.0" "-"
192.168.1.168 - - [06/Dec/2026:10:35:38 +0000] "GET /js/views/AgentAlertDetail.js HTTP/2.0" 200 3878 "-" "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/158.0.0.0 Safari/537.36 Edg/158.0.0.0" "-"
192.168.1.168 - - [06/Dec/2026:10:35:38 +0000] "GET /js/views/AgentWorkspace.js HTTP/2.0" 200 39095 "-" "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/158.0.0.0 Safari/537.36 Edg/158.0.0.0" "-"
192.168.1.168 - - [06/Dec/2026:10:35:38 +0000] "GET /js/views/HandoverList.js HTTP/2.0" 200 7545 "-" "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/158.0.0.0 Safari/537.36 Edg/158.0.0.0" "-"
192.168.1.168 - - [06/Dec/2026:10:35:38 +0000] "GET /js/agent-util.js HTTP/2.0" 200 3540 "-" "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/158.0.0.0 Safari/537.36 Edg/158.0.0.0" "-"
192.168.1.168 - - [06/Dec/2026:10:35:38 +0000] "GET /js/components/PipelineProgress.js HTTP/2.0" 200 6748 "-" "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/158.0.0.0 Safari/537.36 Edg/158.0.0.0" "-"
192.168.1.168 - - [06/Dec/2026:10:35:38 +0000] "GET /js/views/AlertManagerPanel.js HTTP/2.0" 200 11968 "-" "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/158.0.0.0 Safari/537.36 Edg/158.0.0.0" "-"
192.168.1.168 - - [06/Dec/2026:10:35:38 +0000] "GET /js/xterm-clip.js HTTP/2.0" 200 1451 "-" "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/158.0.0.0 Safari/537.36 Edg/158.0.0.0" "-"
192.168.1.168 - - [06/Dec/2026:10:35:38 +0000] "GET /js/agent-rca.js HTTP/2.0" 200 9028 "-" "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/158.0.0.0 Safari/537.36 Edg/158.0.0.0" "-"
192.168.1.168 - - [06/Dec/2026:10:35:38 +0000] "GET /js/views/AgentRcaCard.js HTTP/2.0" 200 2869 "-" "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/158.0.0.0 Safari/537.36 Edg/158.0.0.0" "-"
192.168.1.168 - - [06/Dec/2026:10:35:38 +0000] "GET /js/views/NotificationCenterPanel.js HTTP/2.0" 200 5080 "-" "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/158.0.0.0 Safari/537.36 Edg/158.0.0.0" "-"
192.168.1.168 - - [06/Dec/2026:10:35:38 +0000] "GET /favicon.ico HTTP/2.0" 200 962 "-" "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/158.0.0.0 Safari/537.36 Edg/158.0.0.0" "-"
2026/12/06 10:36:11 [error] 10#10: *144891 open() "/usr/share/nginx/html/vendor/socket.io.min.js.map" failed (2: No such file or directory), client: 192.168.1.168, server: _, request: "GET /vendor/socket.io.min.js.map HTTP/2.0", host: "192.168.20.20"
192.168.1.168 - - [06/Dec/2026:10:36:11 +0000] "GET /vendor/socket.io.min.js.map HTTP/2.0" 404 555 "-" "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/158.0.0.0 Safari/537.36 Edg/158.0.0.0" "-"
2026/12/06 10:36:11 [error] 10#10: *144891 open() "/usr/share/nginx/html/vendor/xterm.js.map" failed (2: No such file or directory), client: 192.168.1.168, server: _, request: "GET /vendor/xterm.js.map HTTP/2.0", host: "192.168.20.20"
2026/12/06 10:36:11 [error] 10#10: *144891 open() "/usr/share/nginx/html/vendor/xterm-addon-fit.js.map" failed (2: No such file or directory), client: 192.168.1.168, server: _, request: "GET /vendor/xterm-addon-fit.js.map HTTP/2.0", host: "192.168.20.20"
192.168.1.168 - - [06/Dec/2026:10:36:11 +0000] "GET /vendor/xterm.js.map HTTP/2.0" 404 555 "-" "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/158.0.0.0 Safari/537.36 Edg/158.0.0.0" "-"
192.168.1.168 - - [06/Dec/2026:10:36:11 +0000] "GET /vendor/xterm-addon-fit.js.map HTTP/2.0" 404 555 "-" "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/158.0.0.0 Safari/537.36 Edg/158.0.0.0" "-"
2026/12/06 10:40:38 [error] 10#10: *144891 upstream timed out (110: Operation timed out) while reading response header from upstream, client: 192.168.1.168, server: _, request: "GET /api/auth/me HTTP/2.0", upstream: "http://172.18.0.2:3000/api/auth/me", host: "192.168.20.20"
192.168.1.168 - - [06/Dec/2026:10:40:38 +0000] "GET /api/auth/me HTTP/2.0" 504 569 "-" "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/158.0.0.0 Safari/537.36 Edg/158.0.0.0" "-"
192.168.1.168 - - [06/Dec/2026:10:43:41 +0000] "POST /api/auth/login HTTP/2.0" 504 569 "-" "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/158.0.0.0 Safari/537.36 Edg/158.0.0.0" "-"
2026/12/06 10:43:41 [error] 10#10: *145000 upstream timed out (110: Operation timed out) while reading response header from upstream, client: 192.168.1.168, server: _, request: "POST /api/auth/login HTTP/2.0", upstream: "http://172.18.0.2:3000/api/auth/login", host: "192.168.20.20"
192.168.1.168 - - [06/Dec/2026:10:45:16 +0000] "POST /api/auth/login HTTP/2.0" 504 569 "-" "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/158.0.0.0 Safari/537.36 Edg/158.0.0.0" "-"
2026/12/06 10:45:16 [error] 10#10: *145000 upstream timed out (110: Operation timed out) while reading response header from upstream, client: 192.168.1.168, server: _, request: "POST /api/auth/login HTTP/2.0", upstream: "http://172.18.0.2:3000/api/auth/login", host: "192.168.20.20"
2026/12/06 10:46:36 [error] 8#8: *145004 open() "/usr/share/nginx/html/vendor/xterm.js.map" failed (2: No such file or directory), client: 192.168.1.168, server: _, request: "GET /vendor/xterm.js.map HTTP/2.0", host: "192.168.20.20"
2026/12/06 10:46:36 [error] 8#8: *145004 open() "/usr/share/nginx/html/vendor/socket.io.min.js.map" failed (2: No such file or directory), client: 192.168.1.168, server: _, request: "GET /vendor/socket.io.min.js.map HTTP/2.0", host: "192.168.20.20"
192.168.1.168 - - [06/Dec/2026:10:46:36 +0000] "GET /vendor/xterm.js.map HTTP/2.0" 404 555 "-" "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/158.0.0.0 Safari/537.36 Edg/158.0.0.0" "-"
192.168.1.168 - - [06/Dec/2026:10:46:36 +0000] "GET /vendor/socket.io.min.js.map HTTP/2.0" 404 555 "-" "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/158.0.0.0 Safari/537.36 Edg/158.0.0.0" "-"
192.168.1.168 - - [06/Dec/2026:10:46:36 +0000] "GET /vendor/x