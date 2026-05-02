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

### 3. Go to [this side](https://www.duckdns.org) and setup duckdns
![duckdns](docs/media/duckdns.png)
When you create a domain, you will get a token. Paste the token and domain name to env file. Then run duckdns.sh to update the ip address of your domain.
```shellcd tools
./setup-duckdns.sh
```

### 4. Run setup-nginx.sh to setup nginx
```shellcd tools
./setup-nginx.sh
```