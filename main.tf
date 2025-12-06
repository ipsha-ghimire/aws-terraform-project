terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "6.23.0"
    }
  }
}

//first step is to define aws provider
provider "aws" {
  region = "us-east-1"
}

//creating a vpc
resource "aws_vpc" "testprodvpc" {
  cidr_block = "10.0.0.0/16"
  tags = {
    Name = "prodvpc"
  }
}
//creating an internet gateway
resource "aws_internet_gateway" "prodinternetgw" {
  vpc_id = aws_vpc.testprodvpc.id

  tags = {
    Name = "testprod-igw"
  }
}
//creating a route table
resource "aws_route_table" "testprodroutetable" {
  vpc_id = aws_vpc.testprodvpc.id

  route {
    cidr_block = "0.0.0.0/0" // this says if traffic is trying to reach the internet send it through the internet gateway
    // this cidr is a destination network,where we are trying to reach
    gateway_id = aws_internet_gateway.prodinternetgw.id
  }

  route {
    cidr_block = aws_vpc.testprodvpc.cidr_block
    gateway_id = "local"
  }

  tags = {
    Name = "testprod-rt"
  }
}
//creating a subnet
resource "aws_subnet" "prodsubnet-public" {
  vpc_id            = aws_vpc.testprodvpc.id
  cidr_block        = "10.0.1.0/24"
  availability_zone = "us-east-1a"
  tags = {
    Name = "prodpublicsubnet"
  }
}

//associating route table with subnet
resource "aws_route_table_association" "subnetassociation" {
  subnet_id      = aws_subnet.prodsubnet-public.id
  route_table_id = aws_route_table.testprodroutetable.id
}

//for route table to internet gateway ,we dont attach route table to internet gateway like we attach subnet,we jus create a route to it like 0.0.0.0/0


//creating a security group
resource "aws_security_group" "prodsecuritygroup" {
  name        = "different rule for accessing the contents inside my prod vpc"
  description = "Allow inbound traffic and all outbound traffic"
  vpc_id      = aws_vpc.testprodvpc.id

  tags = {
    Name = "prod-sg-rules"
  }
}
//defining rules for security group
resource "aws_vpc_security_group_ingress_rule" "prodinboundrule_443" {
  security_group_id = aws_security_group.prodsecuritygroup.id
  # cidr_ipv4         = aws_vpc.testprodvpc.cidr_block   //i have only allowed the ip range from the vpc to access the contents  inside the vpc for now,but later change to all as its a web server
  cidr_ipv4   = "0.0.0.0/0"
  from_port   = 443
  ip_protocol = "tcp"
  to_port     = 443
}

resource "aws_vpc_security_group_ingress_rule" "prodinboundrule_80" {
  security_group_id = aws_security_group.prodsecuritygroup.id
  # cidr_ipv4         = aws_vpc.testprodvpc.cidr_block  //same here too as port 443
  cidr_ipv4   = "0.0.0.0/0"
  from_port   = 80
  ip_protocol = "tcp"
  to_port     = 80
}
//allowing ssh
resource "aws_vpc_security_group_ingress_rule" "prodinboundrule_22" {
  security_group_id = aws_security_group.prodsecuritygroup.id
  # cidr_ipv4         = aws_vpc.testprodvpc.cidr_block  //same here too as port 443  /you can give only your ip address for more security
  cidr_ipv4   = "0.0.0.0/0" //for testing only,,dont use this otherwise consider restricting this in production
  from_port   = 22
  ip_protocol = "tcp"
  to_port     = 22
}

resource "aws_vpc_security_group_egress_rule" "prodoutboundrule" {
  security_group_id = aws_security_group.prodsecuritygroup.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1" # semantically equivalent to all ports
}

# creating a  network interface (assigning private ip for internal communication)  //this is basically a  physical card(if this was physical) that attaches to the ec2 instance for network communication 
resource "aws_network_interface" "privatenetworkinterface" {
  subnet_id       = aws_subnet.prodsubnet-public.id
  private_ips     = ["10.0.1.20"] //this is basicaaly the ip of network interface or you can say the ip of ec2 instance (used for internal commnucation ,the communication through internet uses public or elastic ip)
  security_groups = [aws_security_group.prodsecuritygroup.id]
}

//creating a network interface attaching elastic ip(this is basically a public ip that does not gets changed on resource start stop etc) for internet communication

resource "aws_eip" "publicnetworkinterface" {
  domain                    = "vpc"
  network_interface         = aws_network_interface.privatenetworkinterface.id
  associate_with_private_ip = "10.0.1.20"
  depends_on                = [aws_internet_gateway.prodinternetgw]
}

//creating server(ec2 instacne with ubuntu installed) and install and run apache2 web server in it.

resource "aws_instance" "prodec2instance" {
  ami               = "ami-0ecb62995f68bb549"
  instance_type     = "t3.micro"
  availability_zone = "us-east-1a"
  key_name          = "terraform-learn"
  primary_network_interface {
    network_interface_id = aws_network_interface.privatenetworkinterface.id
  }
  tags = {
    Name = "prodec2instance"
  }
  user_data = <<-EOF
  #!/bin/bash
  sudo apt update -y
  sudo apt install apache2 -y
  sudo systemctl start apache2
  sudo bash -c 'echo "<h1>started my apache web server through terraform</h1>" >/var/www/html/index.html'
  EOF
}
