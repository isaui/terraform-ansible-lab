# Terraform, Ansible, and k3s Lab

Lab ini melanjutkan demo Terraform-Ansible sebelumnya. Terraform menyediakan
tiga EC2 dan jalur jaringan, Ansible membentuk cluster k3s, lalu Kubernetes
menjalankan workload. Targetnya memahami batas tanggung jawab setiap lapisan,
bukan membangun platform production.

```text
Terraform                  Ansible                    Kubernetes
-----------------------    ------------------------   --------------------
3 EC2 + Security Group --> install server + agent --> 3 replica Nginx
public IP untuk SSH        join melalui private IP    Service NodePort
```

## Arsitektur

```text
Operator / Ansible
        | SSH :22 dan demo :30080, hanya dari IP operator
        |
        +-------------------+-------------------+
        |                   |                   |
        v                   v                   v
EC2 k3s-server        EC2 k3s-agent-1      EC2 k3s-agent-2
t3.small              t3.micro             t3.micro
2 vCPU / 2 GiB        2 vCPU / 1 GiB       2 vCPU / 1 GiB
server + SQLite       worker               worker
        |                   |                   |
        +----- private VPC traffic -------------+
              TCP 6443, UDP 8472, TCP 10250
```

Server k3s juga menjalankan agent dan secara default dapat menerima workload.
Karena itu tiga replica dapat berjalan pada tiga mesin walaupun hanya dua host
yang bernama `k3s-agent-*`.

## Aturan belajar

1. Kerjakan satu checkpoint, review hasil, baru lanjut.
2. Tulis sendiri blok Terraform, task Ansible, template, dan manifest.
3. Jangan menyimpan private key atau token k3s dalam Terraform/state.
4. Pin versi k3s; jangan bergantung diam-diam pada `latest`.
5. Jalankan Ansible dua kali untuk menguji idempotensi.
6. Hancurkan seluruh resource setelah sesi selesai.

## Cara memakai playbook ini jika masih pemula

Jangan membaca seluruh dokumen lalu mencoba mengerjakan semuanya sekaligus.
Untuk setiap checkpoint gunakan pola yang sama:

```text
1. Baca "target" checkpoint.
2. Ubah hanya file yang disebut pada checkpoint itu.
3. Jalankan terraform fmt.
4. Jalankan terraform validate.
5. Jalankan terraform plan jika konfigurasi sudah membutuhkannya.
6. Baca error pertama saja; jangan memperbaiki lima hal sekaligus.
7. Cocokkan hasil dengan "kriteria selesai" sebelum lanjut.
```

Arti marker yang dipakai dalam skeleton:

| Marker | Arti |
|---|---|
| `TODO` | bagian yang memang harus kamu isi |
| `<NILAI>` | placeholder; jangan disalin literal |
| `var.nama` | input dari `variables.tf`/`terraform.tfvars` |
| `local.nama` | nilai internal yang dihitung di konfigurasi |
| `resource.type.nama` | object yang dibuat dan dikelola Terraform |
| `data.type.nama` | object AWS yang hanya dibaca Terraform |

Command Terraform dijalankan dari PowerShell pada folder:

```powershell
cd C:\Users\Tecno\Downloads\terraform\demo\terraform-k3s
```

Command Ansible baru dijalankan dari WSL pada folder `ansible/`. Jangan menukar
dua environment ini karena bentuk path Windows dan Linux berbeda.

## Batas scope

Jangan tambahkan custom VPC, NAT Gateway, bastion, HA etcd, external database,
ALB/NLB, EBS CSI, Auto Scaling, Spot, Rancher, Argo CD, monitoring, atau CI/CD.
Hal-hal itu boleh dibahas sebagai peningkatan setelah lab dasar stabil.

## Definition of done

- Terraform membuat satu `t3.small` dan dua `t3.micro` dari satu resource block.
- Semua node dapat dijangkau Ansible.
- Agent join melalui private IP dan ketiga node berstatus `Ready`.
- Tiga pod Nginx tersebar ke tiga node.
- NodePort `30080` dapat diakses dari IP operator.
- Run kedua Ansible tidak membawa perubahan yang tidak perlu.
- `terraform plan` stabil dan resource dihancurkan setelah latihan.

---

## Checkpoint 0 — lingkungan, biaya, dan SSH

### Identitas dan region

```powershell
aws sts get-caller-identity
aws configure get region
```

Gunakan account latihan dan `us-east-1`. Account ini sudah diverifikasi memiliki
quota 16 vCPU Standard; cluster membutuhkan 6 vCPU. Quota bukan saldo gratis,
jadi pantau kredit melalui Billing/Free Tier.

### Default VPC

```powershell
aws ec2 describe-vpcs `
  --region us-east-1 `
  --filters Name=is-default,Values=true `
  --query "Vpcs[].{VpcId:VpcId,Cidr:CidrBlock,Default:IsDefault}" `
  --output table
```

Jika kosong, berhenti. Membuat VPC baru berada di luar scope.

### SSH key khusus

Dari `demo/terraform-k3s`:

```powershell
New-Item -ItemType Directory -Path .local\ssh -Force
ssh-keygen `
  -t ed25519 `
  -f ".local\ssh\terraform-k3s" `
  -C "terraform-k3s-demo"

ssh-keygen -lf .local\ssh\terraform-k3s
ssh-keygen -lf .local\ssh\terraform-k3s.pub
```

Fingerprint harus sama. Hanya `.pub` yang dibaca Terraform. Jangan pernah
menampilkan private key di terminal, chat, variable, output, atau state.

Pastikan Terraform tersedia di PowerShell dan Ansible di Ubuntu WSL:

```powershell
terraform version
```

```bash
ansible --version
ansible-playbook --version
```

Kriteria: identitas, region, VPC, quota, dan key benar; belum ada resource baru.

---

## Checkpoint 1 — backend, provider, dan input

Checkpoint ini belum membuat EC2. Tujuannya hanya mengajari Terraform versi
berapa yang dipakai, provider apa yang diperlukan, dan nilai mana yang boleh
berubah menurut pengguna.

### Kenali empat file konfigurasi

| File | Pertanyaan yang dijawab |
|---|---|
| `backend.tf` | state Terraform disimpan di mana? |
| `versions.tf` | Terraform/provider versi apa yang boleh dipakai? |
| `variables.tf` | input apa yang diterima dan apa guardrail-nya? |
| `terraform.tfvars` | berapa nilai aktual untuk komputer/account ini? |

`backend.tf` sudah memakai key state terpisah:

```text
demo/terraform-k3s/terraform.tfstate
```

Jangan membuat ulang bucket bootstrap atau memakai state lab Docker.

Lengkapi `versions.tf` dengan Terraform minimum `1.10.0`, provider
`hashicorp/aws` mayor 6, dan region dari `var.aws_region`.

Bentuk bloknya terdiri dari tiga tingkat:

```text
terraform
└── required_providers
    └── aws
        ├── source
        └── version

provider "aws"
└── region
```

`required_providers` hanya mengatakan plugin mana yang harus diunduh.
`provider "aws"` mengonfigurasi plugin tersebut untuk berbicara ke region yang
dipilih. Keduanya berbeda dan sama-sama diperlukan.

Lengkapi `variables.tf` sesuai TODO. Validation target:

- SSH source valid dan berakhiran `/32`;
- server dibatasi ke `t3.small`;
- agent dibatasi ke `t3.micro`;
- volume minimal 8 GiB.

### Anatomi satu variable

Pelajari bentuk generik ini sebelum menulis enam variable lab:

```hcl
variable "contoh" {
  description = "Penjelasan untuk manusia."
  type        = string
  default     = "nilai-default"

  validation {
    condition     = var.contoh == "nilai-yang-diizinkan"
    error_message = "Jelaskan nilai yang benar."
  }
}
```

Tidak semua variable wajib mempunyai `default`. `ssh_allowed_cidr` sengaja
tidak mempunyai default agar Terraform memaksa operator mengisinya.

Untuk instance type, logika validation yang dicari adalah equality:

```text
server_instance_type harus sama dengan t3.small
agent_instance_type  harus sama dengan t3.micro
```

Untuk volume, gunakan perbandingan angka. Batasi juga nilai maksimum 10 GiB
agar salah ketik seperti `100` tidak menghabiskan kredit.

Validation CIDR melakukan dua pemeriksaan:

```text
can(cidrnetmask(...))       -> bentuk CIDR dapat diparse
endswith(..., "/32")       -> hanya satu alamat IPv4
```

Setelah menulis satu variable, jalankan `terraform fmt` dan `terraform validate`
sebelum menulis variable berikutnya. Dengan begitu lokasi error lebih mudah
ditemukan.

Pembatasan tipe adalah guardrail lab, bukan batas umum Terraform. Salin input:

```powershell
Copy-Item terraform.tfvars.example terraform.tfvars
```

Ganti CIDR dokumentasi dengan public IPv4 operator. Kemudian:

```powershell
terraform fmt
terraform init
terraform validate
```

Expected result:

```text
Success! The configuration is valid.
```

Troubleshooting:

- `Unsupported block type`: biasanya blok diletakkan di dalam blok yang salah;
- `Missing required argument`: atribut wajib belum ditulis;
- `Invalid value for variable`: baca `error_message` validation;
- `Failed to read file`: periksa path public key dan current directory;
- perubahan indentasi saja: jalankan `terraform fmt`, jangan rapikan manual.

Jangan lanjut sebelum konfigurasi dasar valid.

---

## Checkpoint 2 — default network dan Ubuntu AMI

Lengkapi data source berikut secara bertahap:

```text
data.aws_vpc.default
data.aws_subnets.default
data.aws_ami.ubuntu
```

### Apa itu data source?

Data source hanya membaca sesuatu yang sudah ada. Ia tidak membuat VPC, subnet,
atau AMI baru.

```hcl
data "aws_vpc" "default" {
  # aturan pencarian ditulis di sini
}
```

Cara membaca header tersebut:

```text
data             = baca, bukan buat
aws_vpc          = jenis object AWS
default          = nama lokal yang kita pilih
data.aws_vpc.default = address lengkapnya
```

### Langkah A — hanya VPC

Isi data source VPC dahulu. Format, validate, lalu plan:

```powershell
terraform fmt
terraform validate
terraform plan
```

Jangan menulis subnet atau AMI sebelum pencarian VPC berhasil. Verifikasi dengan:

```powershell
terraform console
```

```hcl
data.aws_vpc.default.id
data.aws_vpc.default.cidr_block
```

Hasil ID harus sama dengan AWS CLI checkpoint 0. Keluar memakai `exit`.

### Langkah B — subnet bergantung pada VPC

Data source subnet membutuhkan filter. Bentuk konsep filternya:

```text
filter name   = vpc-id
filter values = list yang berisi data.aws_vpc.default.id
```

`values` harus berbentuk list walaupun hanya mempunyai satu isi. Inilah alasan
nilai VPC ID dibungkus `[...]`. Setelah ditulis:

```powershell
terraform fmt
terraform validate
terraform plan
terraform console
```

```hcl
data.aws_subnets.default.ids
length(data.aws_subnets.default.ids)
sort(data.aws_subnets.default.ids)
sort(data.aws_subnets.default.ids)[0]
```

Jangan menyalin subnet ID hasil console ke file. Resource EC2 nanti harus tetap
mereferensikan expression data source agar konfigurasi tidak terikat satu ID.

### Langkah C — AMI

AMI adalah image awal sistem operasi EC2. `most_recent = true` memilih image
terbaru, tetapi hanya setelah seluruh filter mempersempit hasil ke Ubuntu yang
benar. `owners` memastikan publisher-nya account resmi Canonical.

Filter `name` memeriksa nama AMI; filter `architecture` memeriksa arsitektur CPU.
Keduanya bukan nama bebas yang kita ciptakan, melainkan atribut AWS yang dicari.

VPC harus dicari dengan status default. Subnet difilter memakai ID VPC tersebut,
bukan ID hard-coded. Saat memilih satu subnet, urutkan ID agar deterministik.

Target AMI:

| Filter | Nilai |
|---|---|
| owner | `099720109477` |
| architecture | `x86_64` |
| root-device-type | `ebs` |
| virtualization-type | `hvm` |
| name | `ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-*` |

Kita tidak memakai `t4g.*` karena Graviton adalah ARM64 sedangkan AMI ini
`amd64`.

```powershell
terraform fmt
terraform validate
terraform plan
terraform console
```

Periksa di console:

```hcl
data.aws_vpc.default.id
sort(data.aws_subnets.default.ids)
data.aws_ami.ubuntu.id
data.aws_ami.ubuntu.architecture
```

Keluar dengan `exit`.

Kriteria selesai:

- VPC default ditemukan tepat satu;
- paling sedikit satu subnet ditemukan;
- AMI berasal dari Canonical, Ubuntu 24.04, dan `x86_64`;
- `terraform plan` belum merencanakan resource apa pun;
- tidak ada ID VPC, subnet, atau AMI yang ditulis manual.

Troubleshooting:

- `no matching EC2 VPC found`: region salah atau default VPC sudah tidak ada;
- subnet kosong: filter tidak memakai ID VPC yang benar;
- AMI lebih dari satu tanpa pilihan: `most_recent` belum aktif;
- AMI tidak ditemukan: periksa pola Noble, `amd64`, owner, dan region;
- `Invalid index`: collection subnet kosong, jangan sekadar mengganti index.

---

## Checkpoint 3 — node dan Security Group

### Map node

Lengkapi `local.k3s_nodes` sebagai map berisi `role` dan `instance_type`.

Jangan mulai dari `for_each`. Pahami dahulu data yang ingin kita simpan. Kita
memiliki tiga nama node. Setiap nama mempunyai dua informasi berbeda:

| Nama/key | Role | Instance type |
|---|---|---|
| `k3s-server` | `server` | nilai variable server |
| `k3s-agent-1` | `agent` | nilai variable agent |
| `k3s-agent-2` | `agent` | nilai variable agent |

Karena nilainya bukan hanya satu string, bentuknya adalah map of objects:

```hcl
locals {
  k3s_nodes = {
    k3s-server = {
      role          = "server"
      instance_type = var.server_instance_type
    }

    k3s-agent-1 = {
      role          = "agent"
      instance_type = var.agent_instance_type
    }

    k3s-agent-2 = {
      role          = "agent"
      instance_type = var.agent_instance_type
    }
  }
}
```

Cara membaca kurungnya dari luar ke dalam:

```text
locals {                       kumpulan nilai internal
  k3s_nodes = {                sebuah map
    k3s-server = {             satu entry; key-nya k3s-server
      role = "server"          atribut pertama object
      instance_type = ...      atribut kedua object
    }
  }
}
```

Mengapa bukan `toset(["..."])` seperti lab Docker? Pada lab Docker semua mesin
mempunyai spesifikasi sama. Di sini server dan agent mempunyai role serta ukuran
berbeda, jadi setiap key membutuhkan object sebagai value.

Sebelum membuat EC2, periksa map:

```powershell
terraform fmt
terraform validate
terraform console
```

```hcl
local.k3s_nodes
local.k3s_nodes["k3s-server"]
local.k3s_nodes["k3s-server"].instance_type
keys(local.k3s_nodes)
```

Expected nilai terakhir server adalah `t3.small`. Keluar dengan `exit`.

Target address harus stabil:

```text
aws_instance.k3s_node["k3s-server"]
aws_instance.k3s_node["k3s-agent-1"]
aws_instance.k3s_node["k3s-agent-2"]
```

Jangan membuat tiga resource EC2 terpisah.

### Bagaimana `for_each` membaca map

Di dalam resource nanti:

```hcl
for_each = local.k3s_nodes
```

Terraform mengulang resource tiga kali. Pada setiap pengulangan tersedia:

| Iterasi | `each.key` | `each.value.role` | `each.value.instance_type` |
|---:|---|---|---|
| 1 | `k3s-server` | `server` | `t3.small` |
| 2 | `k3s-agent-1` | `agent` | `t3.micro` |
| 3 | `k3s-agent-2` | `agent` | `t3.micro` |

Jadi `instance_type` resource tidak diisi `var.server_instance_type` secara
langsung. Ia diisi `each.value.instance_type`, karena nilai berubah menurut
entry map yang sedang diproses.

### Akses operator dan internal cluster

Buat key pair serta satu Security Group. Ingress operator:

Kerjakan urutannya: key pair, SG kosong, rule operator, rule internal, lalu
egress. Setelah setiap kelompok, format dan plan. Jangan menulis EC2 dahulu.

#### Key pair

Resource AWS key pair menerima teks public key:

```text
file(var.ssh_public_key_path)
```

Fungsi `file()` membaca isi file `.pub`. Jangan menunjuk file tanpa suffix
`.pub`, karena itu kemungkinan private key.

#### Security Group versus rule

`aws_security_group` membuat wadah kebijakan. Resource
`aws_vpc_security_group_ingress_rule` membuat satu aturan masuk. Provider AWS
versi ini sengaja memakai resource rule terpisah, sehingga satu port biasanya
menjadi satu block.

Contoh bentuk rule operator untuk dipelajari:

```hcl
resource "aws_vpc_security_group_ingress_rule" "contoh" {
  security_group_id = aws_security_group.k3s_nodes.id
  ip_protocol       = "tcp"
  from_port         = 12345
  to_port           = 12345
  cidr_ipv4         = var.ssh_allowed_cidr
  description       = "Contoh dari IP operator"
}
```

Jangan salin port `12345`; ganti sesuai tabel target. `from_port` dan `to_port`
sama karena kita membuka satu port, bukan rentang.

| Protocol | Port | Source | Fungsi |
|---|---:|---|---|
| TCP | 22 | `var.ssh_allowed_cidr` | SSH |
| TCP | 30080 | `var.ssh_allowed_cidr` | NodePort demo |

Ingress internal harus memakai `referenced_security_group_id` yang menunjuk SG
yang sama:

Rule internal berbeda hanya pada sumbernya:

```hcl
referenced_security_group_id = aws_security_group.k3s_nodes.id
```

Jangan menambahkan `cidr_ipv4` dalam block yang sama. Satu rule memakai salah
satu jenis source. Self-reference berarti: izinkan paket jika network interface
sumber juga dipasangi SG k3s ini.

| Protocol | Port | Source | Fungsi |
|---|---:|---|---|
| TCP | 6443 | SG k3s | API/supervisor |
| UDP | 8472 | SG k3s | Flannel VXLAN |
| TCP | 10250 | SG k3s | kubelet API/metrics |

Self-reference mengizinkan interface yang sama-sama memakai SG tersebut. Route
dalam VPC saja belum membuka port. UDP 8472 tidak boleh memakai `0.0.0.0/0`.
Port 2379-2380 tidak dibutuhkan karena ini single-server SQLite, bukan HA etcd.

Izinkan seluruh egress IPv4 untuk APT, binary, dan image pull.

Setelah seluruh rule ditulis:

```powershell
terraform fmt
terraform validate
terraform plan
```

Baca plan satu rule per satu. Pastikan hanya SSH dan 30080 yang mempunyai CIDR
operator. Port 6443, 8472, dan 10250 harus memperlihatkan referensi SG, bukan
`0.0.0.0/0`.

### EC2

Buat semua node melalui satu resource dan `for_each`:

- instance type berasal dari map;
- subnet pertama dipilih setelah ID diurutkan;
- public IP aktif untuk SSH lab;
- komunikasi k3s tetap memakai private IP;
- gp3 terenkripsi 10 GiB dan delete on termination;
- IMDSv2 wajib;
- CPU credits T3 memakai mode `standard`;
- tag `Role` berasal dari map.

K3s tidak dipasang melalui `user_data`: Terraform menyediakan VM, Ansible
mengelola OS dan cluster.

### Anatomi resource EC2

Dengan nama resource pada implementasi lab saat ini (`aws_key_pair.key` dan
`aws_security_group.group`), blok EC2 lengkapnya adalah:

```hcl
resource "aws_instance" "k3s_node" {
  for_each = local.k3s_nodes

  ami                         = data.aws_ami.ubuntu.id
  instance_type               = each.value.instance_type
  subnet_id                   = sort(data.aws_subnets.default.ids)[0]
  associate_public_ip_address = true
  key_name                    = aws_key_pair.key.key_name
  vpc_security_group_ids      = [aws_security_group.group.id]

  root_block_device {
    encrypted             = true
    volume_type           = "gp3"
    volume_size           = var.root_volume_size
    delete_on_termination = true
  }

  metadata_options {
    http_endpoint = "enabled"
    http_tokens   = "required"
  }

  credit_specification {
    cpu_credits = "standard"
  }

  tags = {
    Name        = "demo-${each.key}"
    Environment = "demo"
    ManagedBy   = "Terraform"
    Project     = "terraform-k3s"
    Role        = each.value.role
  }
}
```

Salin sebagai satu block utuh. Jangan mengganti `each.value.instance_type`
dengan satu variable tetap; expression itulah yang menghasilkan server small dan
dua agent micro. Jika kamu mengganti nama lokal resource `key` atau `group`, semua
referensinya juga harus diganti konsisten.

Hubungan sumber nilai:

| Atribut EC2 | Sumber nilai | Mengapa |
|---|---|---|
| `ami` | `data.aws_ami.ubuntu.id` | memakai hasil pencarian AMI |
| `instance_type` | `each.value.instance_type` | berbeda server/agent |
| `subnet_id` | subnet ID terurut index 0 | pilihan stabil |
| `key_name` | atribut key pair | memasang public key |
| `vpc_security_group_ids` | list berisi ID SG | atribut meminta list |
| tag `Name` | interpolasi `each.key` | nama unik di console |
| tag `Role` | `each.value.role` | membedakan server/agent |

Perhatikan bentuk singular dan list:

```text
subnet_id                 = satu string
key_name                  = satu string
vpc_security_group_ids    = list string, walau hanya satu SG
```

Referensi resource otomatis membuat dependency. Tidak perlu menambah
`depends_on` untuk AMI, subnet, key pair, atau SG.

`root_block_device`, `metadata_options`, dan `credit_specification` adalah nested
block di dalam resource EC2, bukan resource terpisah. Setelah setiap nested block
ditambahkan, jalankan format dan validate.

Sebelum apply, buka console:

```powershell
terraform console
```

```hcl
{ for name, node in local.k3s_nodes : name => node.instance_type }
sort(data.aws_subnets.default.ids)[0]
```

Hasil expression map pertama harus menunjukkan satu `t3.small` dan dua
`t3.micro`. Perintah di `terraform console` hanya untuk memeriksa nilai; kamu
tidak menulis output di console. Setelah selesai memeriksa, ketik `exit`.

### Tulis tiga output di `outputs.tf`

Sekarang buka file `outputs.tf` dan ganti TODO dengan tiga block lengkap berikut:

```hcl
output "node_public_ips" {
  description = "Public IP setiap node untuk koneksi SSH dan inventory Ansible."
  value = {
    for name, instance in aws_instance.k3s_node :
    name => instance.public_ip
  }
}

output "node_private_ips" {
  description = "Private IP setiap node untuk komunikasi internal k3s."
  value = {
    for name, instance in aws_instance.k3s_node :
    name => instance.private_ip
  }
}

output "nodeport_urls" {
  description = "URL NodePort demo pada setiap node."
  value = {
    for name, instance in aws_instance.k3s_node :
    name => "http://${instance.public_ip}:30080"
  }
}
```

Ini adalah kode file, bukan perintah PowerShell dan bukan input untuk
`terraform console`.

Cara membaca output pertama:

```text
for name, instance in aws_instance.k3s_node
    |       |
    |       +-- satu EC2 yang sedang diproses
    +---------- key: k3s-server, k3s-agent-1, atau k3s-agent-2

name => instance.public_ip
  |              |
  |              +-- nilai public IP EC2 itu
  +----------------- key pada map hasil output
```

Setelah `apply`, bentuk hasilnya kira-kira:

```text
node_public_ips = {
  "k3s-agent-1" = "PUBLIC_IP_AGENT_1"
  "k3s-agent-2" = "PUBLIC_IP_AGENT_2"
  "k3s-server"  = "PUBLIC_IP_SERVER"
}
```

Public IP dipakai untuk SSH/Ansible. Private IP dipakai antarnode k3s. URL
NodePort baru akan menjawab setelah Ansible memasang k3s dan Deployment Nginx.
Jangan output token, private key, atau kubeconfig.

### Plan dan apply

Semua command berikut dijalankan dari PowerShell pada folder
`demo/terraform-k3s`, bukan dari console Terraform.

#### 1. Rapikan dan validasi file

```powershell
terraform fmt
terraform fmt -check
terraform validate
```

Target validation:

```text
Success! The configuration is valid.
```

#### 2. Buat plan, tetapi belum membuat EC2

```powershell
terraform plan -out=tfplan
```

`terraform plan` hanya membaca konfigurasi/AWS dan menyimpan rencana ke file
lokal `tfplan`. Pada tahap ini EC2 belum dibuat.

#### 3. Tampilkan plan agar dapat diperiksa

```powershell
terraform show tfplan
```

Pastikan tepat tiga EC2, satu small, dua micro, dan tidak ada NAT, load balancer,
database, atau resource demo lain. Cari address berikut di output:

```text
aws_instance.k3s_node["k3s-server"]
aws_instance.k3s_node["k3s-agent-1"]
aws_instance.k3s_node["k3s-agent-2"]
```

Untuk saat ini berhenti setelah review plan jika belum siap memakai kredit AWS.

#### 4. Apply hanya setelah plan benar

Command berikut benar-benar membuat resource dan mulai memakai kredit:

```powershell
terraform apply tfplan
```

Setelah apply berhasil, tampilkan semua output:

```powershell
terraform output
```

Catat waktu mulai agar cluster tidak terlupakan.

### Kriteria selesai checkpoint 3

- plan menunjukkan tiga address EC2 dengan key nama, bukan index angka;
- ukuran instance tepat satu small dan dua micro;
- semua EC2 memakai SG dan subnet yang sama;
- trafik cluster menggunakan rule self-reference;
- tidak ada private key/token pada plan;
- setelah apply, enam output IP tersedia dan tiga status check EC2 lulus.

### Troubleshooting checkpoint 3

- `Invalid for_each argument`: pastikan `local.k3s_nodes` benar-benar map;
- `each.value is object`: akses atributnya, misalnya `.instance_type`;
- `Incorrect attribute value type` pada SG: bungkus ID dalam list `[...]`;
- `InvalidKeyPair.NotFound`: gunakan resource key pair, bukan nama tebakan;
- `VcpuLimitExceeded`: periksa instance lain; cluster ini hanya 6 dari quota 16;
- SSH timeout setelah apply: tunggu status check, periksa `/32`, route, dan SG;
- plan menunjukkan tiga `t3.small`: `instance_type` kemungkinan memakai variable
  server langsung, bukan `each.value.instance_type`.

---

## Checkpoint 4 — inventory dan koneksi

Terraform dan Ansible tidak otomatis berbagi state dalam lab ini. Terraform
mencetak IP; kamu menyalinnya ke inventory. Proses manual ini sengaja dipakai
agar hubungan antara address AWS dan alias Ansible terlihat jelas.

### Langkah A — baca output tanpa menebak

```powershell
terraform output node_public_ips
terraform output node_private_ips
```

Jangan mengambil IP dari plan lama. Public IP dapat berubah setelah instance
destroy/create. Gunakan output dari state aktif.

```powershell
Copy-Item ansible\inventory.ini.example ansible\inventory.ini
```

Isi alamat berdasarkan output Terraform:

```text
ansible_host = public IP untuk SSH dari laptop
private_ip   = private IP untuk trafik k3s
```

Anatomi satu baris inventory:

```ini
k3s-agent-1 ansible_host=54.10.20.30 private_ip=172.31.10.11
```

| Bagian | Fungsi |
|---|---|
| `k3s-agent-1` | alias stabil yang dipakai playbook |
| `ansible_host` | alamat yang benar-benar di-SSH Ansible |
| `private_ip` | variable buatan kita untuk konfigurasi k3s |

Jangan mengganti alias dengan IP. Template nanti memakai alias tersebut sebagai
hostname Kubernetes.

Inventory membentuk hierarki:

```text
k3s_cluster
├── k3s_server
└── k3s_agents
```

`k3s_server` harus tepat satu host. Lengkapi `ansible.cfg` dengan target:

```ini
[defaults]
inventory = inventory.ini
remote_user = ubuntu
private_key_file = ~/.ssh/terraform-k3s
host_key_checking = False
interpreter_python = auto_silent

[privilege_escalation]
become = True

[ssh_connection]
ssh_args = -o ControlMaster=no -o ControlPersist=no -o ControlPath=none
```

Host key checking hanya dinonaktifkan untuk lab singkat. Dari WSL:

Karena file pada mount `/mnt/c` terlihat terlalu terbuka bagi OpenSSH, salin
private key ke filesystem Linux WSL dan kunci permission-nya:

```bash
install -d -m 700 ~/.ssh
cp ../.local/ssh/terraform-k3s ~/.ssh/terraform-k3s
chmod 600 ~/.ssh/terraform-k3s
```

Jangan menyalin public key sebagai pengganti private key. Verifikasi fingerprint
salinan jika perlu dengan `ssh-keygen -lf ~/.ssh/terraform-k3s`.

Sebelum memakai Ansible, uji SSH biasa ke satu host:

```bash
ssh -i ~/.ssh/terraform-k3s ubuntu@<SERVER_PUBLIC_IP>
```

Jika berhasil, ketik `exit`. Tes ini memisahkan masalah AWS/SSH dari masalah
konfigurasi Ansible.

```bash
cd /mnt/c/Users/Tecno/Downloads/terraform/demo/terraform-k3s/ansible
export ANSIBLE_CONFIG="$PWD/ansible.cfg"

ansible-inventory --graph
ansible-inventory --host k3s-server
ansible k3s_cluster -m ansible.builtin.ping
```

`ansible.builtin.ping` bukan ICMP ping. Ia membuka SSH, login, menjalankan module
Python kecil di remote host, lalu mengharapkan `pong`. Hasil `pong` membuktikan
inventory, public IP, SG port 22, user Ubuntu, key, dan Python bekerja.

Private key sengaja dibaca dari `~/.ssh`, bukan langsung dari `/mnt/c`, karena
OpenSSH menolak permission `0777` pada private key di mount Windows.

Kriteria: ketiga host `pong`, public dan private IP tidak tertukar, k3s belum
dipasang.

Troubleshooting:

- `UNREACHABLE` timeout: periksa public IP dan SSH `/32`;
- `Permission denied (publickey)`: key/user salah atau public key berbeda;
- `Could not match supplied host pattern`: nama group/indentasi inventory salah;
- hanya dua host muncul: periksa `ansible-inventory --graph` sebelum playbook;
- WSL menggantung: pastikan SSH multiplexing dinonaktifkan seperti contoh cfg;
- public IP berubah: perbarui inventory setelah recreate, jangan ubah private IP
  berdasarkan tebakan.

---

## Checkpoint 5 — persiapan node

Play pertama `site.yml` menyiapkan semua host.

### Kenali bentuk playbook Ansible

Terraform memakai HCL; Ansible memakai YAML. Spasi adalah bagian dari struktur
YAML, jadi gunakan dua spasi dan jangan memakai tab.

```yaml
---
- name: Nama play
  hosts: nama_group_inventory
  become: true
  gather_facts: true

  tasks:
    - name: Nama task pertama
      nama.collection.module:
        parameter: nilai
```

Cara membacanya:

```text
play
├── hosts       target mesin
├── become      jalankan task sebagai root melalui sudo
├── facts       baca informasi OS/network host
└── tasks       langkah yang dijalankan berurutan
```

### Variable yang dipakai semua play

Versi dan lokasi installer berada pada `ansible/group_vars/all.yml`. Ansible
otomatis membaca file ini untuk seluruh host. Kita memakai satu tempat supaya
server dan agent tidak tanpa sengaja menggunakan versi berbeda.

Ganti `<PIN_K3S_VERSION>` dengan satu versi stabil resmi. Tanda `<` dan `>`
menunjukkan placeholder dan tidak boleh dibiarkan ketika playbook dijalankan.

1. Pilih dan pin satu rilis stabil resmi dalam format `v1.xx.y+k3s1`.
2. Pasang `curl` dan `ca-certificates` memakai `ansible.builtin.apt`.
3. Set hostname ke `inventory_hostname` memakai `ansible.builtin.hostname`.
4. Unduh `https://get.k3s.io` ke `/usr/local/src/install-k3s.sh` memakai
   `ansible.builtin.get_url`, mode `0755`.

### Langkah A — package

Bentuk task package yang dibutuhkan:

```yaml
- name: Install packages required by the k3s installer
  ansible.builtin.apt:
    name:
      - curl
      - ca-certificates
    state: present
    update_cache: true
    cache_valid_time: 3600
```

`state: present` berarti package harus tersedia, bukan harus di-upgrade ke versi
terbaru setiap run. `cache_valid_time` mencegah update index APT berulang terlalu
sering.

### Langkah B — hostname

```yaml
- name: Set a unique hostname
  ansible.builtin.hostname:
    name: "{{ inventory_hostname }}"
```

Kurung `{{ ... }}` adalah ekspresi Jinja. `inventory_hostname` menghasilkan
alias node saat ini, bukan public IP.

### Langkah C — download installer

```yaml
- name: Download the official k3s installer
  ansible.builtin.get_url:
    url: https://get.k3s.io
    dest: "{{ k3s_install_script_path }}"
    owner: root
    group: root
    mode: "0755"
```

`get_url` hanya mengunduh file. Ia belum menjalankan installer. Pemisahan ini
membuat error download berbeda jelas dari error instalasi.

Jangan menyalin placeholder versi secara literal. Semua node harus memakai versi
yang sama. Installer disimpan dahulu agar langkah download dan eksekusi terlihat
jelas, bukan disembunyikan dalam shell `curl | sh`.

Sebelum menjalankan playbook penuh:

```bash
ansible-playbook --syntax-check site.yml
ansible-playbook --list-hosts site.yml
```

Syntax check harus lulus dan list-hosts harus mencakup tiga host. Untuk menguji
persiapan tanpa meneruskan instalasi, tambahkan tag `prepare` pada play/task atau
sementara gunakan `--step`. Setelah belajar, jalankan lagi tanpa pembatas.

Troubleshooting:

- `mapping values are not allowed`: indentasi YAML salah atau ada tab;
- placeholder masih tampil: isi `group_vars/all.yml`;
- APT lock: tunggu proses update Ubuntu selesai, jangan hapus lock paksa;
- download timeout: periksa egress SG, public IP, route, dan DNS;
- hostname sama: pastikan task memakai `inventory_hostname`, bukan teks tetap.

---

## Checkpoint 6 — bentuk cluster

Checkpoint ini harus dikerjakan dalam urutan server dahulu, agent kemudian.
Ansible menjalankan play dari atas ke bawah, sehingga fact token yang dibuat pada
host server dapat dibaca oleh play agent selama run yang sama.

Alur data yang ingin dibentuk:

```text
inventory private_ip server
        |
        v
server config -> install -> TCP 6443 sehat -> baca node-token
                                                |
                                                v
                                      fact k3s_join_token
                                                |
                    +---------------------------+
                    |                           |
                    v                           v
             config agent-1              config agent-2
                    |                           |
                    +---------- join -----------+
```

### Server

Isi `templates/server-config.yaml.j2` dengan nilai dari variable Ansible:

```yaml
node-name: "..."
node-ip: "..."
advertise-address: "..."
write-kubeconfig-mode: "0600"
disable:
  - traefik
  - servicelb
```

Versi konkret template-nya berbentuk:

```yaml
node-name: "{{ inventory_hostname }}"
node-ip: "{{ private_ip }}"
advertise-address: "{{ private_ip }}"
write-kubeconfig-mode: "0600"
disable:
  - traefik
  - servicelb
```

File `.j2` bukan dijalankan langsung. Module `template` mengganti ekspresi Jinja
untuk masing-masing host dan menulis hasilnya sebagai YAML biasa pada EC2.

Traefik dan ServiceLB dinonaktifkan karena demo menggunakan NodePort dan ingin
menghemat resource. Render sebagai `/etc/rancher/k3s/config.yaml`, owner root,
mode `0600`, lalu notify handler `restart k3s`.

Jalankan installer dengan `ansible.builtin.command`, environment
`INSTALL_K3S_VERSION` dan `INSTALL_K3S_EXEC=server`. Gunakan
`creates=/etc/systemd/system/k3s.service`. Tunggu TCP 6443 pada private IP.

Kerjakan task server dalam potongan kecil berikut.

#### 1. Buat direktori konfigurasi

```yaml
- name: Create the k3s configuration directory
  ansible.builtin.file:
    path: /etc/rancher/k3s
    state: directory
    owner: root
    group: root
    mode: "0700"
```

#### 2. Render konfigurasi

```yaml
- name: Render the k3s server configuration
  ansible.builtin.template:
    src: templates/server-config.yaml.j2
    dest: /etc/rancher/k3s/config.yaml
    owner: root
    group: root
    mode: "0600"
  notify: Restart k3s
```

`notify` tidak langsung restart. Ia menandai handler agar dijalankan di akhir
play jika template benar-benar berubah.

#### 3. Jalankan installer server sekali

```yaml
- name: Install the k3s server
  ansible.builtin.command:
    cmd: "{{ k3s_install_script_path }}"
    creates: /etc/systemd/system/k3s.service
  environment:
    INSTALL_K3S_VERSION: "{{ k3s_version }}"
    INSTALL_K3S_EXEC: server
```

`creates` membuat command dilewati jika service file sudah ada. Ini guardrail
idempotensi untuk lab, bukan mekanisme upgrade. Mengganti `k3s_version` tidak
otomatis meng-upgrade node karena task tetap dilewati; upgrade adalah latihan
terpisah.

#### 4. Pastikan service dan port sehat

Gunakan module `service` untuk state aktif/enabled, lalu `wait_for`:

```yaml
- name: Wait for the Kubernetes API
  ansible.builtin.wait_for:
    host: "{{ private_ip }}"
    port: 6443
    state: started
    timeout: 120
```

`wait_for` hanya menunggu socket menerima koneksi. Verifikasi Kubernetes yang
lebih dalam dilakukan setelah agent join.

Baca `/var/lib/rancher/k3s/server/node-token` dengan `slurp`, decode base64,
`trim`, dan simpan sebagai fact pada host server. Semua task yang membawa token
harus `no_log: true`.

Task token terdiri dari dua tahap karena `slurp` menghasilkan base64:

```yaml
- name: Read the k3s node token
  ansible.builtin.slurp:
    src: /var/lib/rancher/k3s/server/node-token
  register: k3s_token_raw
  no_log: true

- name: Store the decoded join token as a host fact
  ansible.builtin.set_fact:
    k3s_join_token: "{{ k3s_token_raw.content | b64decode | trim }}"
  no_log: true
```

`register` menyimpan hasil module. `b64decode` mengubah isi kembali menjadi teks
dan `trim` membuang newline. Fact menempel pada host server dalam memory Ansible
selama playbook berjalan.

Handler server diletakkan sejajar dengan `tasks`, bukan di dalam task:

```yaml
handlers:
  - name: Restart k3s
    ansible.builtin.service:
      name: k3s
      state: restarted
```

### Agents

Play agent memiliki pola yang sama dengan play server: buat direktori, render
konfigurasi, jalankan installer, lalu pastikan service hidup. Perbedaannya,
agent harus mengetahui alamat server dan token untuk bergabung.

#### 1. Tentukan server tujuan

Tambahkan `vars` pada play agent, sejajar dengan `tasks`:

```yaml
vars:
  k3s_server_host: "{{ groups['k3s_server'][0] }}"
  k3s_server_url: "https://{{ hostvars[k3s_server_host].private_ip }}:6443"
```

Cara membacanya:

```text
groups['k3s_server']
-> daftar host dalam group k3s_server
-> [0] mengambil host pertama
-> hasilnya disimpan sebagai k3s_server_host
```

Dengan inventory lab, nilai akhirnya kira-kira:

```yaml
k3s_server_host: k3s-server
k3s_server_url: https://172.31.0.66:6443
```

`hostvars[k3s_server_host].private_ip` berarti: buka variable milik host
`k3s-server`, kemudian ambil `private_ip` milik host tersebut.

#### 2. Validasi server dan token

Sebelum memasang agent, pastikan hanya ada satu server dan fact token dari play
server sudah tersedia:

```yaml
- name: Validate the k3s server and join token
  ansible.builtin.assert:
    that:
      - groups["k3s_server"] | length == 1
      - hostvars[k3s_server_host].k3s_join_token is defined
    fail_msg: The lab requires exactly one k3s server with a join token
  no_log: true
```

`assert` hanya memeriksa syarat. Ia tidak membuat server atau token. Task gagal
dengan pesan yang jelas jika syarat tidak terpenuhi. `no_log: true` dipakai
karena task menyentuh variable token.

#### 3. Buat direktori konfigurasi agent

Sama seperti pada server, K3s agent membaca konfigurasi dari
`/etc/rancher/k3s/config.yaml`. Pastikan direktori induknya ada:

```yaml
- name: Create the k3s configuration directory
  ansible.builtin.file:
    path: /etc/rancher/k3s
    state: directory
    owner: root
    group: root
    mode: "0700"
```

#### 4. Isi template konfigurasi agent

Isi `templates/agent-config.yaml.j2`:

```yaml
server: "{{ k3s_server_url }}"
token: "{{ hostvars[k3s_server_host].k3s_join_token }}"
node-name: "{{ inventory_hostname }}"
node-ip: "{{ private_ip }}"
```

Arti setiap baris:

- `server`: alamat API K3s yang akan dihubungi agent;
- `token`: token milik server sebagai izin untuk bergabung;
- `node-name`: nama agent dari inventory;
- `node-ip`: private IP milik agent yang sedang diproses.

Expression token dibaca dari kiri ke kanan:

```text
hostvars[k3s_server_host]
-> semua variable/fact milik server
-> .k3s_join_token mengambil fact token server
```

Render template ke VM agent:

```yaml
- name: Render the k3s agent configuration
  ansible.builtin.template:
    src: templates/agent-config.yaml.j2
    dest: /etc/rancher/k3s/config.yaml
    owner: root
    group: root
    mode: "0600"
  notify: Restart k3s-agent
  no_log: true
```

Mode `0600` melindungi file karena di dalamnya ada token. `no_log: true`
mencegah isi token tampil pada output Ansible. Jika hasil template berubah,
`notify` menandai handler `Restart k3s-agent` untuk dijalankan di akhir play.

#### 5. Jalankan installer sebagai agent

Installer yang dipakai sama dengan server. Nilai `INSTALL_K3S_EXEC` yang
membedakan perannya:

```yaml
- name: Install the k3s agent
  ansible.builtin.command:
    cmd: "{{ k3s_install_script_path }}"
    creates: /etc/systemd/system/k3s-agent.service
  environment:
    INSTALL_K3S_VERSION: "{{ k3s_version }}"
    INSTALL_K3S_EXEC: agent
```

Environment tersebut kira-kira setara dengan command sementara di VM:

```bash
INSTALL_K3S_VERSION='v1.36.3+k3s1' \
INSTALL_K3S_EXEC='agent' \
/usr/local/src/install-k3s.sh
```

`creates` membuat installer dilewati jika service file agent sudah ada. Jadi
run playbook berikutnya tidak memasang ulang K3s agent.

#### 6. Pastikan service agent hidup

```yaml
- name: Ensure the k3s agent service is running
  ansible.builtin.service:
    name: k3s-agent
    state: started
    enabled: true
```

`state: started` memastikan service sedang berjalan. `enabled: true` memastikan
service otomatis dijalankan lagi ketika VM reboot.

#### 7. Tambahkan handler agent

Letakkan `handlers` sejajar dengan `tasks`, bukan di dalam salah satu task. Nama
handler harus sama persis dengan nilai `notify`:

```yaml
handlers:
  - name: Restart k3s-agent
    ansible.builtin.service:
      name: k3s-agent
      state: restarted
```

Handler hanya berjalan jika task template menghasilkan perubahan. Jika file
config tidak berubah, agent tidak di-restart.

Urutan play penting: server harus sehat dan token tersedia sebelum agent join.
Token tidak masuk Terraform state/repository, tetapi tetap tersimpan secara aman
pada managed host karena dibutuhkan untuk autentikasi agent.

Verifikasi dari server:

```bash
sudo k3s kubectl get nodes -o wide
```

Ketiga node harus unik, `Ready`, dan menampilkan internal IP yang benar. Jika
gagal:

- timeout 6443: periksa private IP dan SG self-reference;
- `NotReady`: baca `journalctl -u k3s` atau `journalctl -u k3s-agent`;
- network pod gagal: periksa UDP 8472;
- token invalid: baca ulang token server, jangan membuat token di tfvars.

### Cara debug tanpa membocorkan token

Periksa service dan log, bukan mencetak config agent:

```bash
ansible k3s_server -b -m ansible.builtin.command -a 'systemctl is-active k3s'
ansible k3s_agents -b -m ansible.builtin.command -a 'systemctl is-active k3s-agent'
ansible k3s_server -b -m ansible.builtin.command -a 'journalctl -u k3s -n 30 --no-pager'
ansible k3s_agents -b -m ansible.builtin.command -a 'journalctl -u k3s-agent -n 30 --no-pager'
```

Jangan menjalankan `cat /etc/rancher/k3s/config.yaml` pada agent dalam chat atau
log bersama, karena file itu berisi token.

Kriteria selesai:

- service `k3s` aktif pada server;
- service `k3s-agent` aktif pada kedua agent;
- ketiga nama muncul tepat sekali dan `Ready`;
- internal IP sesuai output Terraform;
- token tidak terlihat pada recap/output;
- run kedua tidak menjalankan installer kembali.

---

## Checkpoint 7 — workload dan idempotensi

Sampai checkpoint 6, hasil kita adalah cluster Kubernetes yang hidup tetapi
belum menjalankan aplikasi buatan kita. Pada checkpoint ini kita akan:

1. mendeskripsikan aplikasi Nginx dalam manifest Kubernetes;
2. mengirim manifest itu dari laptop ke server K3s melalui Ansible;
3. meminta Kubernetes membuat tiga Pod;
4. membuka aplikasi melalui NodePort `30080`;
5. membuktikan bahwa run kedua tidak membuat perubahan lagi.

Terraform tidak dipakai untuk membuat Pod. Terraform tetap bertanggung jawab
atas infrastruktur AWS, sedangkan Kubernetes bertanggung jawab atas aplikasi di
dalam cluster.

```text
Terraform  -> EC2, Security Group, key pair
Ansible    -> OS, K3s, file manifest, perintah kubectl
Kubernetes -> Deployment, Pod, Service
```

### Implementasi langsung per file

Bagian ini adalah bentuk final yang dapat langsung dipindahkan berdasarkan nama
file. Penjelasan setiap field tetap tersedia setelah bagian implementasi.

#### File 1 — `ansible/files/nginx-demo.yaml`

Ganti seluruh isi file dengan:

```yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: nginx-demo
spec:
  replicas: 3
  selector:
    matchLabels:
      app: nginx-demo
  template:
    metadata:
      labels:
        app: nginx-demo
    spec:
      affinity:
        podAntiAffinity:
          requiredDuringSchedulingIgnoredDuringExecution:
            - labelSelector:
                matchExpressions:
                  - key: app
                    operator: In
                    values:
                      - nginx-demo
              topologyKey: kubernetes.io/hostname
      containers:
        - name: nginx
          image: nginx:stable-alpine
          ports:
            - name: http
              containerPort: 80
          readinessProbe:
            httpGet:
              path: /
              port: http
            initialDelaySeconds: 2
            periodSeconds: 5
---
apiVersion: v1
kind: Service
metadata:
  name: nginx-demo
spec:
  type: NodePort
  selector:
    app: nginx-demo
  ports:
    - name: http
      port: 80
      targetPort: http
      nodePort: 30080
```

#### File 2 — `ansible/site.yml`

Jangan mengganti play sebelumnya. Ganti hanya play terakhir yang dimulai dengan
`- name: Verify the cluster and deploy the demo workload` sampai akhir file:

```yaml
- name: Verify the cluster and deploy the demo workload
  hosts: k3s_server
  become: true
  gather_facts: false

  tasks:
    - name: Wait until all three k3s nodes are registered
      ansible.builtin.command:
        cmd: k3s kubectl get nodes -o name
      register: k3s_registered_nodes
      changed_when: false
      until: k3s_registered_nodes.stdout_lines | length == 3
      retries: 24
      delay: 5

    - name: Wait until every k3s node is Ready
      ansible.builtin.command:
        cmd: k3s kubectl wait --for=condition=Ready nodes --all --timeout=120s
      changed_when: false

    - name: Create the Kubernetes lab directory
      ansible.builtin.file:
        path: /opt/k3s-lab
        state: directory
        owner: root
        group: root
        mode: "0755"

    - name: Copy the Nginx manifest
      ansible.builtin.copy:
        src: files/nginx-demo.yaml
        dest: /opt/k3s-lab/nginx-demo.yaml
        owner: root
        group: root
        mode: "0644"

    - name: Apply the Nginx manifest
      ansible.builtin.command:
        cmd: k3s kubectl apply -f /opt/k3s-lab/nginx-demo.yaml
      register: nginx_apply
      changed_when: >-
        'created' in nginx_apply.stdout or
        'configured' in nginx_apply.stdout

    - name: Wait for the Nginx rollout
      ansible.builtin.command:
        cmd: k3s kubectl rollout status deployment/nginx-demo --timeout=120s
      changed_when: false

    - name: Verify the NodePort locally
      ansible.builtin.uri:
        url: http://127.0.0.1:30080/
        status_code: 200
      register: nginx_health
      until: nginx_health.status == 200
      retries: 10
      delay: 3
      changed_when: false

    - name: Get the k3s nodes
      ansible.builtin.command:
        cmd: k3s kubectl get nodes -o wide
      register: k3s_nodes
      changed_when: false

    - name: Show the k3s nodes
      ansible.builtin.debug:
        var: k3s_nodes.stdout_lines

    - name: Get the Nginx pods and their assigned nodes
      ansible.builtin.command:
        cmd: k3s kubectl get pods -o wide
      register: nginx_pods
      changed_when: false

    - name: Show the Nginx pod placement
      ansible.builtin.debug:
        var: nginx_pods.stdout_lines
```

#### Terminal — validasi dan jalankan

Dari direktori `ansible`:

```bash
export ANSIBLE_CONFIG="$PWD/ansible.cfg"
ansible-playbook --syntax-check site.yml
ansible-playbook --list-hosts site.yml
ansible-playbook site.yml
ansible-playbook site.yml
```

Run pertama membuat workload. Run kedua dipakai untuk membuktikan idempotensi.
Setelah blok implementasi ini selesai disalin, gunakan penjelasan berikut untuk
memahami alasan setiap bagiannya.

### 7.1 — pahami empat object sebelum menulis YAML

| Istilah | Arti sederhana |
|---|---|
| Container | proses Nginx yang dibuat dari image |
| Pod | unit terkecil yang dijalankan Kubernetes; membungkus container |
| Deployment | pengawas yang memastikan jumlah Pod sesuai `replicas` |
| Service | alamat stabil yang mengarahkan trafik ke Pod terpilih |

Target akhir kita:

```text
Deployment nginx-demo
└── replicas: 3
    ├── Pod nginx pada k3s-server
    ├── Pod nginx pada k3s-agent-1
    └── Pod nginx pada k3s-agent-2

Service nginx-demo
└── memilih semua Pod dengan label app=nginx-demo
    └── membuka NodePort 30080
```

K3s tidak otomatis mengetahui Pod mana yang milik Service. Hubungan itu dibuat
dengan label:

```text
Pod mempunyai label:       app=nginx-demo
Service mencari selector:  app=nginx-demo
```

Jika salah satu ditulis `nginx_demo` atau `nginx`, Service tidak menemukan Pod
walaupun Pod berstatus `Running`.

### 7.2 — tulis Deployment

Isi object pertama pada `ansible/files/nginx-demo.yaml`. Empat field paling atas
dibaca sebagai berikut:

```yaml
apiVersion: apps/v1       # versi API untuk object Deployment
kind: Deployment          # jenis object yang dibuat
metadata:
  name: nginx-demo        # nama object di dalam cluster
spec:                     # kondisi akhir yang kita inginkan
```

Deployment membutuhkan tiga label yang saling cocok:

```yaml
spec:
  replicas: 3
  selector:
    matchLabels:
      app: nginx-demo
  template:
    metadata:
      labels:
        app: nginx-demo
```

Cara membacanya:

```text
replicas: 3
-> Deployment harus menjaga tiga Pod tetap hidup

selector.matchLabels
-> Deployment menganggap Pod berlabel app=nginx-demo sebagai miliknya

template.metadata.labels
-> setiap Pod baru yang dibuat diberi label app=nginx-demo
```

Di dalam `template.spec`, tentukan container dan health check:

```yaml
containers:
  - name: nginx
    image: nginx:stable-alpine
    ports:
      - name: http
        containerPort: 80
    readinessProbe:
      httpGet:
        path: /
        port: http
      initialDelaySeconds: 2
      periodSeconds: 5
```

`containerPort: 80` mendokumentasikan bahwa Nginx mendengarkan port 80 di dalam
Pod. Ini tidak membuka Security Group AWS.

`readinessProbe` meminta Kubernetes mengakses `/` pada port container. Selama
probe belum berhasil, Pod belum menerima trafik dari Service walaupun proses
container sudah mulai berjalan.

### 7.3 — paksa tiga Pod tersebar ke tiga node

Tanpa aturan tambahan, scheduler boleh menaruh dua atau tiga Pod pada node yang
sama. Untuk lab ini gunakan required pod anti-affinity:

```yaml
affinity:
  podAntiAffinity:
    requiredDuringSchedulingIgnoredDuringExecution:
      - labelSelector:
          matchExpressions:
            - key: app
              operator: In
              values:
                - nginx-demo
        topologyKey: kubernetes.io/hostname
```

Cara membacanya:

```text
Cari Pod dengan label app=nginx-demo.
Jika sebuah hostname sudah menjalankan Pod tersebut,
jangan letakkan Pod nginx-demo lain pada hostname yang sama.
```

Karena ada tiga replica dan tiga node, hasil yang diharapkan adalah satu Pod per
node. Label role `worker` tidak diperlukan untuk aturan ini. Server K3s juga
boleh menjalankan workload secara default.

Kata `required` berarti aturan ini wajib. Jika hanya dua node yang `Ready`, Pod
ketiga tetap `Pending`. Itu bukan kerusakan Nginx; scheduler memang tidak
menemukan hostname ketiga yang memenuhi aturan.

### 7.4 — tambahkan Service NodePort

Satu file YAML boleh berisi lebih dari satu object. Pisahkan Deployment dan
Service dengan `---`:

```yaml
---
apiVersion: v1
kind: Service
metadata:
  name: nginx-demo
spec:
  type: NodePort
  selector:
    app: nginx-demo
  ports:
    - name: http
      port: 80
      targetPort: http
      nodePort: 30080
```

Arti port-nya:

```text
laptop
  -> public IP salah satu EC2, port 30080  (nodePort)
  -> Service nginx-demo, port 80           (port)
  -> port bernama http pada Pod            (targetPort)
  -> container Nginx, port 80
```

NodePort `30080` tersedia pada setiap node, bukan hanya node tempat Pod berada.
Security Group Terraform sudah membuka TCP `30080` hanya dari
`ssh_allowed_cidr`, sehingga orang lain di internet tidak seharusnya dapat
mengaksesnya.

`ServiceLB` boleh tetap dinonaktifkan. Service kita bertipe `NodePort`, bukan
`LoadBalancer`, sehingga tidak membutuhkan ServiceLB.

### 7.5 — bentuk lengkap `nginx-demo.yaml`

Setelah potongan-potongan di atas digabungkan, file
`ansible/files/nginx-demo.yaml` menjadi:

```yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: nginx-demo
spec:
  replicas: 3
  selector:
    matchLabels:
      app: nginx-demo
  template:
    metadata:
      labels:
        app: nginx-demo
    spec:
      affinity:
        podAntiAffinity:
          requiredDuringSchedulingIgnoredDuringExecution:
            - labelSelector:
                matchExpressions:
                  - key: app
                    operator: In
                    values:
                      - nginx-demo
              topologyKey: kubernetes.io/hostname
      containers:
        - name: nginx
          image: nginx:stable-alpine
          ports:
            - name: http
              containerPort: 80
          readinessProbe:
            httpGet:
              path: /
              port: http
            initialDelaySeconds: 2
            periodSeconds: 5
---
apiVersion: v1
kind: Service
metadata:
  name: nginx-demo
spec:
  type: NodePort
  selector:
    app: nginx-demo
  ports:
    - name: http
      port: 80
      targetPort: http
      nodePort: 30080
```

### 7.6 — tunggu tiga node terdaftar

Sekarang lengkapi play terakhir di `ansible/site.yml`. Play ini berjalan hanya
pada `k3s_server` karena `kubectl` cukup dijalankan dari satu tempat yang
mempunyai akses admin ke cluster.

Task pertama membaca daftar node berulang kali sampai jumlahnya tiga:

```yaml
- name: Wait until all three k3s nodes are registered
  ansible.builtin.command:
    cmd: k3s kubectl get nodes -o name
  register: k3s_registered_nodes
  changed_when: false
  until: k3s_registered_nodes.stdout_lines | length == 3
  retries: 24
  delay: 5
```

Urutan operasinya:

```text
command menjalankan kubectl get nodes
-> register menyimpan output dalam k3s_registered_nodes
-> stdout_lines mengubah baris output menjadi list
-> length menghitung jumlah item
-> until mengulang task sampai jumlahnya 3
```

Dengan `retries: 24` dan `delay: 5`, Ansible menunggu maksimal kira-kira dua
menit. `changed_when: false` digunakan karena `kubectl get` hanya membaca state.

Setelah jumlahnya tiga, tunggu semua node memiliki condition `Ready`:

```yaml
- name: Wait until every k3s node is Ready
  ansible.builtin.command:
    cmd: k3s kubectl wait --for=condition=Ready nodes --all --timeout=120s
  changed_when: false
```

Pemisahan dua task ini penting: `kubectl wait --all` hanya menunggu node yang
sudah terdaftar. Tanpa task penghitung, command bisa berhasil saat baru satu atau
dua node yang muncul.

### 7.7 — salin manifest dari laptop ke server

File `nginx-demo.yaml` saat ini berada di laptop/WSL. Buat direktori tujuan pada
VM server terlebih dahulu:

```yaml
- name: Create the Kubernetes lab directory
  ansible.builtin.file:
    path: /opt/k3s-lab
    state: directory
    owner: root
    group: root
    mode: "0755"
```

Kemudian kirim file dengan module `copy`:

```yaml
- name: Copy the Nginx manifest
  ansible.builtin.copy:
    src: files/nginx-demo.yaml
    dest: /opt/k3s-lab/nginx-demo.yaml
    owner: root
    group: root
    mode: "0644"
```

Arah perpindahannya:

```text
ansible/files/nginx-demo.yaml pada laptop
-> /opt/k3s-lab/nginx-demo.yaml pada VM k3s-server
```

Module `copy` idempotent. Run pertama berstatus `changed`; run berikutnya `ok`
jika isi, owner, dan mode file tidak berubah.

### 7.8 — apply manifest secara idempotent

Jalankan manifest yang sudah berada di server:

```yaml
- name: Apply the Nginx manifest
  ansible.builtin.command:
    cmd: k3s kubectl apply -f /opt/k3s-lab/nginx-demo.yaml
  register: nginx_apply
  changed_when: >-
    'created' in nginx_apply.stdout or
    'configured' in nginx_apply.stdout
```

`register` menangkap output `kubectl apply`, misalnya:

```text
deployment.apps/nginx-demo created
service/nginx-demo created
```

Kemungkinan output:

| Output `kubectl apply` | Arti | Status Ansible |
|---|---|---|
| `created` | object baru dibuat | `changed` |
| `configured` | object lama diperbarui | `changed` |
| `unchanged` | object sudah sesuai | `ok` |

Module `command` biasanya menganggap command sukses sebagai `changed`.
`changed_when` memperbaiki pelaporannya berdasarkan output nyata dari kubectl.
Ini bukan menyembunyikan perubahan; justru membedakan perubahan dan pembacaan
secara lebih akurat.

### 7.9 — tunggu Deployment selesai

`apply` berhasil belum berarti semua image selesai ditarik dan semua Pod sudah
siap. Tunggu Deployment memenuhi tiga replica:

```yaml
- name: Wait for the Nginx rollout
  ansible.builtin.command:
    cmd: k3s kubectl rollout status deployment/nginx-demo --timeout=120s
  changed_when: false
```

Task gagal jika rollout melewati 120 detik. Jika gagal, jangan langsung apply
ulang. Periksa Pod dan event:

```bash
sudo k3s kubectl get pods -o wide
sudo k3s kubectl describe deployment nginx-demo
sudo k3s kubectl get events --sort-by=.lastTimestamp
```

### 7.10 — uji NodePort dari dalam cluster

Uji endpoint melalui node server:

```yaml
- name: Verify the NodePort locally
  ansible.builtin.uri:
    url: http://127.0.0.1:30080/
    status_code: 200
  register: nginx_health
  until: nginx_health.status == 200
  retries: 10
  delay: 3
  changed_when: false
```

`uri` mengirim HTTP request. `status_code: 200` adalah hasil yang dianggap
berhasil. Jika Nginx belum siap, task mencoba lagi maksimal sepuluh kali dengan
jeda tiga detik.

Mengapa `127.0.0.1:30080` pada server bisa mencapai Pod di agent? NodePort
menerima trafik pada node mana pun, Service memilih Pod tujuan, lalu jaringan
cluster meneruskan paket ke node tempat Pod berada.

### 7.11 — tampilkan node dan lokasi Pod

Command read-only disimpan dengan `register`, lalu ditampilkan menggunakan
`debug`:

```yaml
- name: Get the k3s nodes
  ansible.builtin.command:
    cmd: k3s kubectl get nodes -o wide
  register: k3s_nodes
  changed_when: false

- name: Show the k3s nodes
  ansible.builtin.debug:
    var: k3s_nodes.stdout_lines

- name: Get the Nginx pods and their assigned nodes
  ansible.builtin.command:
    cmd: k3s kubectl get pods -o wide
  register: nginx_pods
  changed_when: false

- name: Show the Nginx pod placement
  ansible.builtin.debug:
    var: nginx_pods.stdout_lines
```

Pada output Pod, periksa kolom `NODE`. Karena anti-affinity, ketiga nama berikut
harus muncul:

```text
k3s-server
k3s-agent-1
k3s-agent-2
```

### 7.12 — uji dari laptop

Dapatkan URL yang dibuat Terraform:

```bash
cd ..
terraform output nodeport_urls
```

Ambil salah satu public IP node. Dari PowerShell:

```powershell
Invoke-WebRequest http://<NODE_PUBLIC_IP>:30080 -UseBasicParsing |
  Select-Object -ExpandProperty StatusCode
```

Targetnya:

```text
200
```

Atau buka `http://<NODE_PUBLIC_IP>:30080` di browser. Halaman bawaan Nginx harus
muncul.

Jika health check `127.0.0.1:30080` di server berhasil tetapi akses dari laptop
gagal, Deployment dan Service sudah bekerja. Periksa layer AWS:

- public IP yang digunakan harus masih benar;
- Security Group harus membuka TCP `30080`;
- `ssh_allowed_cidr` harus cocok dengan public IP internet lo saat ini.

### 7.13 — buktikan idempotensi

Jalankan dari direktori `ansible`:

```bash
export ANSIBLE_CONFIG="$PWD/ansible.cfg"
ansible-playbook --syntax-check site.yml
ansible-playbook --list-hosts site.yml
ansible-playbook site.yml
ansible-playbook site.yml
```

Arti pengecekan:

| Perintah | Yang dibuktikan |
|---|---|
| `--syntax-check` | struktur YAML dan task dikenali Ansible |
| `--list-hosts` | setiap play menargetkan group yang benar |
| run pertama | cluster/workload dibuat atau diperbarui |
| run kedua | desired state sudah tercapai |

Target recap run kedua:

```text
unreachable=0
failed=0
changed=0
```

`changed_when: false` hanya boleh dipakai pada query dan health check yang memang
tidak mengubah state. Jangan memasangnya pada `template`, `copy`, instalasi, atau
service hanya agar recap terlihat bersih.

Dari direktori Terraform, jalankan juga:

```bash
terraform plan
```

Targetnya `No changes`. Deployment Kubernetes tidak muncul dalam plan karena
Terraform lab ini hanya mengelola resource AWS.

### 7.14 — troubleshooting dari luar ke dalam

| Gejala | Periksa lebih dahulu | Command yang membantu |
|---|---|---|
| EC2 tidak bisa di-SSH | public IP, SG 22, key | `ansible all -m ping` |
| agent gagal join | token, private IP, TCP 6443 | `journalctl -u k3s-agent` |
| node belum `Ready` | service dan jaringan cluster | `kubectl get nodes -o wide` |
| Pod `Pending` | node Ready dan anti-affinity | `kubectl describe pod <nama>` |
| Pod `ImagePullBackOff` | internet/egress dan nama image | `kubectl describe pod <nama>` |
| Pod `Running`, Service tanpa endpoint | label Pod versus selector | `kubectl get endpoints nginx-demo` |
| localhost NodePort gagal | Pod, Service, endpoint | `kubectl get pods,svc,endpoints` |
| localhost berhasil, laptop gagal | SG 30080 dan CIDR operator | `terraform output nodeport_urls` |
| run kedua masih `changed` | task pertama yang changed | baca output sebelum recap |

Gunakan urutan diagnosis ini:

```text
AWS/SSH
-> service k3s
-> node terdaftar dan Ready
-> Pod Running dan Ready
-> Service mempunyai endpoint
-> NodePort lokal berhasil
-> akses public berhasil
```

Jangan mengubah manifest Nginx jika masalahnya ternyata Security Group, dan
jangan membuka port ke `0.0.0.0/0` hanya untuk menghindari diagnosis.

---

## Checkpoint 8 — penjelasan dan cleanup

Checkpoint terakhir mempunyai dua tujuan: memastikan lo dapat menjelaskan apa
yang sudah dibangun, lalu menghapus resource berbayar secara terkendali.

### Command cleanup langsung

Tidak ada file Ansible yang perlu diubah pada checkpoint ini. Jalankan dari
direktori `demo/terraform-k3s`:

```bash
terraform state list
terraform plan -destroy -out=destroy.tfplan
terraform show destroy.tfplan
```

Periksa output `terraform show`. Jika hanya resource lab yang akan dihancurkan,
lanjutkan:

```bash
terraform apply destroy.tfplan
terraform state list
```

Jangan menjalankan blok `apply` sebelum isi destroy plan diperiksa. Penjelasan
lengkap mengenai resource yang dihapus dan backend tersedia di bagian berikut.

### 8.1 — ceritakan alur sistem per layer

Gunakan urutan ini jika harus menjelaskan lab kepada orang lain.

#### Layer 1: Terraform dan AWS

```text
Terraform membaca default VPC, subnet, dan AMI Ubuntu.
Terraform membuat key pair, satu Security Group, dan tiga EC2.
Public IP dipakai Ansible/operator; private IP dipakai komunikasi cluster.
```

Security Group membatasi trafik berdasarkan fungsi:

| Port | Sumber | Fungsi |
|---|---|---|
| TCP 22 | public IP operator `/32` | SSH Ansible |
| TCP 30080 | public IP operator `/32` | demo NodePort |
| TCP 6443 | Security Group yang sama | API K3s antarnode |
| UDP 8472 | Security Group yang sama | Flannel VXLAN |
| TCP 10250 | Security Group yang sama | kubelet |

#### Layer 2: Ansible dan sistem operasi

```text
Ansible membaca inventory.
Ansible masuk ke public IP ketiga VM sebagai ubuntu.
become: true membuat task administratif berjalan sebagai root.
Ansible memasang dependency, mengatur hostname, dan mengunduh installer K3s.
```

#### Layer 3: pembentukan cluster K3s

```text
k3s-server menjalankan control plane dan datastore SQLite.
Server menghasilkan node-token.
Ansible membaca token dan menyimpannya sebagai host fact sementara.
Agent memakai private URL server dan token untuk bergabung.
```

Token membuktikan agent diizinkan masuk. Private IP membuat trafik cluster tidak
perlu melewati internet publik.

#### Layer 4: workload Kubernetes

```text
Deployment menjaga tiga Pod Nginx.
Anti-affinity menyebarkan satu Pod ke setiap hostname.
Service memilih Pod melalui label app=nginx-demo.
NodePort 30080 menyediakan jalur uji dari laptop.
```

Traefik dan ServiceLB tidak dipakai karena lab tidak membuat Ingress atau
Service `LoadBalancer`.

### 8.2 — pahami batas lab

Cluster ini cocok untuk belajar, bukan rancangan production high availability:

- hanya ada satu server/control plane;
- datastore memakai SQLite lokal;
- jika server mati, control plane tidak tersedia;
- upgrade dan backup belum diotomatisasi;
- public IP langsung menempel pada semua node;
- belum ada cloud controller, storage class AWS khusus, autoscaling, atau IAM
  workload.

Berbeda dengan EKS, pada K3s di EC2 lo bertanggung jawab atas availability
control plane, backup datastore, upgrade Kubernetes, patch OS, sertifikat,
penggantian node, dan integrasi cloud.

### 8.3 — checklist sebelum cleanup

Jangan langsung menghancurkan resource sebelum hasil belajar diverifikasi.
Pastikan semua poin ini terpenuhi:

```text
[ ] terraform plan menghasilkan No changes
[ ] ketiga node berstatus Ready
[ ] tiga Pod Nginx berstatus Running/Ready
[ ] kolom NODE menunjukkan tiga hostname berbeda
[ ] Service nginx-demo mempunyai NodePort 30080
[ ] URL public menghasilkan HTTP 200
[ ] run kedua Ansible tidak failed/unreachable dan idealnya changed=0
```

Command ringkas dari server:

```bash
sudo k3s kubectl get nodes -o wide
sudo k3s kubectl get deployment nginx-demo
sudo k3s kubectl get pods -o wide
sudo k3s kubectl get service nginx-demo
sudo k3s kubectl get endpoints nginx-demo
```

### 8.4 — pahami apa yang akan dihapus Terraform

`terraform destroy` hanya menghapus managed resource yang tercatat dalam state
stack `terraform-k3s`. Ia tidak menjalankan uninstall K3s satu per satu. Ketika
EC2 dihapus, OS, K3s, Pod, dan file di disk node ikut hilang bersama instance.

Resource utama yang diharapkan masuk destroy plan:

```text
3 x aws_instance.k3s_node
1 x aws_security_group.group
5 x ingress Security Group rule
1 x egress Security Group rule
1 x aws_key_pair.key
```

Data source seperti default VPC, subnet, dan AMI hanya dibaca; Terraform tidak
menghapusnya.

Bucket backend juga tidak dibuat oleh state stack ini. Karena itu bucket tidak
boleh muncul dalam destroy plan dan tetap ada setelah lab dihancurkan.

### 8.5 — buat dan periksa saved destroy plan

Jalankan dari direktori `demo/terraform-k3s`, bukan direktori `ansible`:

```bash
terraform state list
terraform plan -destroy -out=destroy.tfplan
terraform show destroy.tfplan
```

Arti setiap perintah:

| Perintah | Fungsi |
|---|---|
| `terraform state list` | menunjukkan resource yang dikelola stack ini |
| `plan -destroy` | menghitung apa yang akan dihapus tanpa menghapusnya |
| `-out=destroy.tfplan` | menyimpan rencana yang sudah diperiksa |
| `terraform show` | menampilkan isi saved plan untuk audit |

Periksa bahwa plan hanya berisi resource lab `terraform-k3s`. Berhenti jika
terlihat bucket backend, resource demo lain, atau resource yang tidak lo kenali.

### 8.6 — jalankan cleanup

Jika saved plan sudah benar:

```bash
terraform apply destroy.tfplan
```

Perintah ini menerapkan plan yang tadi diperiksa. Ini lebih aman daripada
menjalankan `terraform destroy` baru yang belum dilihat isinya.

Setelah selesai:

```bash
terraform state list
```

Tidak boleh ada managed resource lab yang tertinggal. Instance akan masuk state
`shutting-down`/`terminated`; public IPv4 otomatis dilepas dan root EBS volume
dihapus karena `delete_on_termination = true`.

### 8.7 — verifikasi di AWS

Terraform selesai bukan alasan untuk mengabaikan console. Periksa:

1. EC2 Instances: tidak ada instance `demo-k3s-*` yang masih running/stopped;
2. EBS Volumes: tidak ada volume lab dalam keadaan `available`;
3. Elastic IP: lab ini seharusnya tidak membuat Elastic IP;
4. Security Groups: group lab sudah terhapus;
5. Billing/Cost Explorer: tidak ada resource lab yang terus menghasilkan biaya.

Jika AWS CLI tersedia, cari instance bertag project:

```bash
aws ec2 describe-instances \
  --region us-east-1 \
  --filters \
    Name=tag:Project,Values=terraform-k3s \
    Name=instance-state-name,Values=pending,running,stopping,stopped \
  --query 'Reservations[].Instances[].{Name:Tags[?Key==`Name`]|[0].Value,State:State.Name}'
```

Output kosong berarti tidak ada instance aktif atau stopped dengan tag tersebut.

### 8.8 — jangan hapus backend sembarangan

State stack ini disimpan di bucket backend yang dibuat melalui proyek bootstrap.
Bucket itu dapat dipakai oleh stack lain dan sengaja tidak ikut cleanup
`terraform-k3s`.

Hapus backend hanya jika semua syarat berikut benar:

- semua stack yang memakainya sudah dihancurkan;
- state tidak lagi dibutuhkan;
- versioned object lama sudah ditinjau;
- lo sengaja sedang melakukan cleanup proyek bootstrap.

Jika belum yakin, biarkan backend tetap ada. Memisahkan lifecycle backend dari
resource lab mencegah Terraform menghapus tempat penyimpanan state yang sedang
dipakainya sendiri.

## Referensi resmi

- https://docs.k3s.io/installation/requirements
- https://docs.k3s.io/quick-start
- https://docs.k3s.io/installation/configuration
- https://docs.k3s.io/architecture
- https://registry.terraform.io/providers/hashicorp/aws/latest/docs
- https://docs.ansible.com/ansible/latest/playbook_guide/playbooks_intro.html
- https://kubernetes.io/docs/concepts/workloads/controllers/deployment/
- https://kubernetes.io/docs/concepts/services-networking/service/
