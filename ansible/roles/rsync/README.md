# rsync-server role
## Summary
rsync server installation and configration
## Variables
* rsync_hosts_allow  
  allow hosts
* rsync_shares  
  rsync module
  ```yaml
  rsync_shares:
    - name: otp
      path: /share/otp
      uid: root
      gid: root
      read_only: no
      list: yes
      comment: Just for synchronizing re 2fa
      auth_users:
        - rsync2fa
  ```
* rsync_users  
  user and password
## Other
### reference
* https://github.com/JonasAlfredsson/ansible-role-rsync_server
