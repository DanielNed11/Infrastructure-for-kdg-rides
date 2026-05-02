# Infrastructure initialization
### Prepare environment
Prepare config.env in /tools. Make sure the working directory has execution permission.
```shellcd tools
chmod +x /tools/*.sh
```

### 1. Run setup-vm.sh to create vm and setup firewall rules with setup-firewall.sh
```shellcd tools
./setup-vm.sh
./setup-firewall.sh
```

### 2. Install nginx
```shellcd tools
sudo apt update
sudo apt install -y nginx curl ca-certificates
sudo systemctl enable nginx
sudo systemctl start nginx
sudo systemctl status nginx
```