# Infrastructure initialization
**NOTE: if it's your first time running the infrastructure setup, please follow the steps below. If you have already set up the infrastructure and want to update or redeploy it, you can skip to the last section.**

### Prepare environment
Prepare config.env in /tools. Make sure the working directory has execution permission.
```shellcd tools
chmod +x /tools/*.sh
```
You might also need to install gcloud cli and authenticate with your google account. You can follow the instructions [here](https://cloud.google.com/sdk/docs/install) to install gcloud cli.
```shellcd tools
gcloud auth login
gcloud config set project YOUR_PROJECT_ID
gcloud config set compute/zone europe-west1-b
gcloud config list
```
### 1. Run setup-vm.sh to create vm and setup firewall rules with setup-firewall.sh
```shellcd tools
./setup-vm.sh
./setup-firewall.sh
```

### 2. Go to [this side](https://www.duckdns.org) and setup duckdns
![duckdns](docs/media/duckdns.png)
When you create a domain, you will get a token. Paste the token and domain name to env file. Then run duckdns.sh to update the ip address of your domain.
```shellcd tools
./setup-duckdns.sh
```

### 3. Run setup-nginx.sh to setup nginx
```shellcd tools
./setup-nginx.sh
```
Test the connection with curl. If you get 502 Bad Gateway, it means nginx is working but the backend is not running. You can ignore it for now, we will setup the backend in the next steps.

On Linux
```shellcd tools 
# If you have curl installed, you can skip first two commands.
sudo apt-get upgrade
sudo apt-get install curl

curl -I http://kdg-rides.duckdns.org
```
On Windows (PowerShell)
```powershell
curl -I http://kdg-rides.duckdns.org
// OR
Invoke-WebRequest -Uri http://kdg-rides.duckdns.org -Method Head
```

### 4. Setup HTTPS connection

Run
```shell
./setup-ssl.sh
```
**NOTE: If VM's IP address changes, you need to run setup-duckdns.sh again to update the IP address in duckdns and regenerate the SSL certificate.
Don't forget to change the IP in the .env file. The update may take a few minutes to apply changes in duckdns.**

When script is done, test the connection with curl again.
```shellcd tools
curl -I http://kdg-rides.duckdns.org
curl -I https://kdg-rides.duckdns.org
```
Expect 301 from the first command and 200 or 502 from the second command.

### 5. Run setup-cloud-sql.sh to setup cloud sql proxy
```shellcd tools
./setup-cloud-sql.sh
```
Running this script may take a few minutes.

# Deleting the infrastructure
To delete the infrastructure, run the following command:
```shellcd tools
./delete-infra.sh
```
In case you use Git Bash use --yes flag to avoid confirmation prompt:
```shellcd tools
./delete-infra.sh --yes
```

# Updating or redeploying the infrastructure
To update or deploy the infrastructure again at once you can run the following script:
```shellcd tools
./setup-all.sh
```
The estimated time for the whole process is around 20 minutes. This script will run all the setup scripts in order, so you don't have to run them one by one. It will also check if the infrastructure is already set up and skip the steps that are already done.