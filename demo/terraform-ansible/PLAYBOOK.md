# Terraform, Ansible, and Docker Lab

Tujuan lab ini adalah memahami pembagian tanggung jawab Terraform dan Ansible
dengan membuat dua server Docker sederhana. Lab harus dapat diselesaikan dalam
satu hari dan dapat dijelaskan dengan tenang saat wawancara.

Jangan mengejar arsitektur production. Targetnya adalah memahami alur berikut:

```text
Terraform                 Ansible                    Docker
-----------               ----------------          ----------------
2 EC2 public    ------->  konfigurasi host  ------>  1 web container
Security Group            instalasi Docker           pada setiap EC2
SSH key                    deploy + verifikasi
```

## Aturan belajar

1. Tulis sendiri blok Terraform dan task Ansible.
2. Kerjakan satu checkpoint, verifikasi, lalu lanjutkan.
3. Jangan menambahkan resource atau tool yang tidak diminta.
4. Gunakan dokumentasi untuk mencari bentuk blok atau module.
5. Jika meminta bantuan AI, minta review error atau satu hint terlebih dahulu.
6. Jalankan playbook dua kali untuk membuktikan idempotensi.
7. Hancurkan resource AWS setelah latihan selesai.

## Batas scope

Lab ini sengaja memakai default VPC dan EC2 dengan public IP. Jangan tambahkan:

- custom VPC atau subnet;
- ALB dan target group;
- private subnet, NAT Gateway, bastion, atau SSM;
- Auto Scaling Group;
- dynamic inventory;
- Ansible roles atau Vault;
- Docker Compose, database, atau monitoring;
- CI/CD.

Hal-hal tersebut boleh disebut sebagai peningkatan production saat wawancara,
tetapi tidak perlu diimplementasikan hari ini.

## Arsitektur akhir

```text
Operator / Ansible
        |
        | SSH :22, hanya dari IP operator
        |
        +--------------------+--------------------+
        |                                         |
        v                                         v
EC2 docker-a                                EC2 docker-b
public IP                                   public IP
Ubuntu                                      Ubuntu
Docker                                      Docker
Nginx container :80                        Nginx container :80
        ^                                         ^
        |                                         |
        +---------- HTTP :80 untuk demo ---------+

Kedua EC2 berada di default VPC dan memakai Security Group yang sama.
```

## Definition of done

Lab selesai ketika:

- Terraform membuat tepat dua EC2 dari satu resource block;
- Ansible dapat menjangkau keduanya;
- Docker aktif dan satu container web berjalan pada setiap EC2;
- halaman dari kedua public IP dapat dibuka;
- halaman menunjukkan server mana yang menjawab;
- run kedua Ansible berakhir tanpa perubahan yang tidak diperlukan;
- kamu dapat menjelaskan pembagian tugas Terraform, Ansible, dan Docker.

---

## Checkpoint 0 — lingkungan kerja dan identitas

Jangan menulis konfigurasi sebelum checkpoint ini jelas. Masalah SSH dan
perbedaan path Windows/WSL lebih mudah diselesaikan sebelum EC2 dibuat.

### Tugas A — pastikan account AWS

Periksa identitas dan region AWS dari environment yang akan menjalankan
Terraform:

```powershell
aws sts get-caller-identity
aws configure get region
```

Account harus merupakan account latihan. Region target lab adalah `us-east-1`.

### Tugas B — periksa default VPC

Lab ini tidak membuat network baru. Pastikan default VPC tersedia:

```powershell
aws ec2 describe-vpcs `
  --region us-east-1 `
  --filters Name=is-default,Values=true `
  --query "Vpcs[].{VpcId:VpcId,Cidr:CidrBlock,Default:IsDefault}" `
  --output table
```

Jika hasilnya kosong, berhenti. Jangan memperbesar scope dengan membuat VPC
baru sebelum kita memutuskan pendekatan lain.

### Tugas C — siapkan SSH key

Gunakan pasangan key khusus untuk lab agar tidak mencampurkan key pribadi lain.
Karena Terraform dijalankan dari PowerShell, simpan pasangan awalnya di folder
lokal proyek berikut:

```text
.local/ssh/
├── terraform-ansible       private key — jangan dibagikan
└── terraform-ansible.pub   public key — dibaca Terraform
```

Seluruh `.local/ssh/` diabaikan oleh `.gitignore`. Ini membantu mencegah commit
tidak sengaja, tetapi `.gitignore` bukan mekanisme enkripsi. Siapa pun yang dapat
membaca private key tetap dapat mencoba memakainya.

#### 1. Buat folder dan key dari PowerShell

Pastikan current directory adalah `demo/terraform-ansible`, lalu jalankan:

```powershell
New-Item -ItemType Directory -Path .local\ssh -Force

ssh-keygen `
  -t ed25519 `
  -f ".local\ssh\terraform-ansible" `
  -C "terraform-ansible-demo"
```

Untuk lab singkat, passphrase boleh dikosongkan agar Ansible tidak berhenti
meminta input. Dalam penggunaan nyata, gunakan passphrase dan SSH agent.

Perintah tersebut harus menghasilkan tepat dua file:

```powershell
Get-ChildItem .local\ssh
```

Jangan menjalankan `Get-Content` terhadap file private key dan jangan menaruh
isinya dalam chat, variable Terraform, output Terraform, atau AWS credential.

#### 2. Verifikasi pasangan key

Masih dari root proyek di PowerShell, tampilkan fingerprint kedua file:

```powershell
ssh-keygen -lf .local\ssh\terraform-ansible
ssh-keygen -lf .local\ssh\terraform-ansible.pub
```

Keduanya harus menampilkan fingerprint yang sama. Ini membuktikan private dan
public key merupakan satu pasangan tanpa perlu menampilkan isi private key.

Terraform nantinya membaca public key melalui relative path:

```text
.local/ssh/terraform-ansible.pub
```

Resource AWS key pair hanya menerima public key. Private key tidak pernah
dikirim ke AWS atau dimasukkan ke Terraform state.

#### 3. Gunakan key yang sama dari WSL

Masuk ke WSL, lalu pindah ke root proyek:

```bash
cd /mnt/c/Users/Tecno/Downloads/terraform/demo/terraform-ansible
```

Folder Windows sudah tersedia melalui `/mnt/c`, jadi tidak perlu menyalin key.
Verifikasi bahwa WSL dapat membacanya:

```bash
ssh-keygen -lf .local/ssh/terraform-ansible
ssh-keygen -lf .local/ssh/terraform-ansible.pub
```

Fingerprint keduanya harus sama dengan hasil PowerShell. Dari root proyek,
relative path private key untuk SSH dan Ansible adalah:

```text
.local/ssh/terraform-ansible
```

Jika nanti OpenSSH benar-benar menolak key karena permission `/mnt/c`, barulah
pindahkan salinan private key ke `~/.ssh`. Jangan melakukan langkah tambahan
tersebut sebelum error benar-benar terjadi.

#### 4. Kriteria key siap

- Dua file tersedia di `.local/ssh/`.
- Folder tersebut diabaikan oleh Git.
- Fingerprint private dan public key sama.
- `ssh-keygen` dari WSL dapat membaca key melalui relative path.
- Kamu tahu bahwa hanya file `.pub` yang boleh dikirim ke AWS.

### Tugas D — periksa Ansible

Ansible dijalankan dari WSL/Linux:

```bash
ansible --version
ansible-playbook --version
```

### Kriteria selesai

- Identitas AWS sudah benar.
- Default VPC ditemukan.
- Public dan private SSH key ditemukan.
- Ansible tersedia dari WSL/Linux.
- Tidak ada resource AWS yang dibuat.

### Pertanyaan refleksi

1. Mengapa private key tidak boleh diberikan kepada Terraform?
2. Mengapa Ansible tidak dijalankan langsung dari PowerShell biasa?
3. Apa konsekuensinya jika default VPC account sudah dihapus?

---

## Checkpoint 1 — backend, provider, dan input

Checkpoint ini hanya menyiapkan konfigurasi Terraform. Belum ada EC2.

### Target file

| File | Tanggung jawab |
|---|---|
| `backend.tf` | remote state khusus lab |
| `versions.tf` | versi Terraform, AWS provider, dan region |
| `variables.tf` | input yang memang berubah antar pengguna |
| `terraform.tfvars` | nilai lokal yang tidak masuk repository |

### Tugas A — audit backend

`backend.tf` sudah disediakan agar state lab tidak bercampur dengan webapp.
Pastikan:

| Atribut | Nilai |
|---|---|
| Backend | S3 |
| Key | `demo/terraform-ansible/terraform.tfstate` |
| Region | `us-east-1` |
| Encryption | aktif |
| S3 lockfile | aktif |

Jangan menyalin resource bucket dari folder `bootstrap`.

### Tugas B — provider

Lengkapi `versions.tf` dengan:

- Terraform version constraint;
- provider `hashicorp/aws` versi mayor 6;
- provider AWS pada `us-east-1`.

### Tugas C — variable

Tentukan input minimum berikut:

| Konsep | Alasan menjadi variable |
|---|---|
| AWS region | lokasi deployment |
| instance type | mudah diganti tanpa menyunting resource |
| CIDR sumber SSH | berbeda menurut jaringan operator |
| lokasi public key | berbeda menurut komputer pengguna |

CIDR SSH harus mewakili satu public IPv4 dengan prefix `/32`, bukan
`0.0.0.0/0`.

Salin `terraform.tfvars.example` menjadi `terraform.tfvars`, lalu isi nilai
lokalmu. File hasil salinan sudah diabaikan oleh `.gitignore`.

### Format dan validasi

```powershell
terraform fmt
terraform init
terraform validate
```

### Kriteria selesai

- Backend memakai key lab baru.
- Provider berhasil diinisialisasi.
- `terraform validate` berhasil.
- Belum ada resource EC2, key pair, atau Security Group pada plan.

<details>
<summary>Hint checkpoint 1</summary>

Pisahkan nilai yang merupakan kebijakan lab dari nilai yang memang berubah per
pengguna. Tidak semua literal perlu dijadikan variable.

</details>

---

## Checkpoint 2 — baca network dan AMI

Checkpoint ini hanya memakai data source. Terraform membaca AWS tanpa membuat
resource.

### Data source target

| Data | Fungsi |
|---|---|
| Default VPC | tempat Security Group dan EC2 |
| Default subnets | tempat EC2 dijalankan |
| Ubuntu AMI | image server yang ditemukan secara dinamis |

### Tugas A — default VPC dan subnet

Kerjakan VPC terlebih dahulu karena pencarian subnet membutuhkan VPC ID.

#### A1 — temukan default VPC

Tambahkan data source dengan target address:

```text
data.aws_vpc.default
```

Spesifikasinya:

| Bagian | Nilai/tujuan |
|---|---|
| Data source type | `aws_vpc` |
| Local name | `default` |
| Constraint | hanya VPC yang mempunyai status default |

Jangan memasukkan VPC ID secara manual dan jangan memakai tag `Name` untuk
mencarinya. Status default merupakan atribut VPC milik AWS dan berlaku dalam
region provider yang sedang aktif.

Setelah menulis data source VPC:

```powershell
terraform fmt
terraform validate
terraform plan
terraform console
```

Periksa dua atribut berikut di dalam console:

```hcl
data.aws_vpc.default.id
data.aws_vpc.default.cidr_block
```

Bandingkan ID-nya dengan hasil AWS CLI pada checkpoint 0. Keluar dari console
dengan `exit`.

Jika Terraform mengatakan tidak ada hasil atau menemukan lebih dari satu hasil,
jangan lanjut ke subnet. Periksa region provider dan keberadaan default VPC.

#### A2 — temukan seluruh default subnet

Tambahkan data source kedua dengan target address:

```text
data.aws_subnets.default
```

Data source ini harus memfilter subnet berdasarkan `vpc-id`. Nilai filter harus
berasal dari atribut ID data source VPC sebelumnya, dibungkus sebagai list.
Jangan menulis `vpc-xxxxxxxx` secara manual.

Relasi yang ingin dibentuk adalah:

```text
data.aws_vpc.default.id
          |
          v
filter vpc-id pada data.aws_subnets.default
```

Setelah menulisnya, jalankan format, validate, dan plan kembali. Kemudian buka
console dan periksa:

```hcl
data.aws_subnets.default.ids
length(data.aws_subnets.default.ids)
sort(data.aws_subnets.default.ids)
```

Atribut `ids` berisi collection ID subnet. Jangan mengandalkan urutan asli
collection tersebut. Ketika nanti memilih satu subnet untuk EC2, gunakan hasil
yang sudah diurutkan agar pemilihannya stabil.

Untuk menjaga scope kecil, kedua EC2 boleh memakai subnet pertama dari daftar
yang sudah diurutkan. Distribusi lintas Availability Zone bukan tujuan lab ini.

Verifikasi hasil Terraform dengan AWS CLI. Isi `$vpcId` dari hasil console:

```powershell
$vpcId = "vpc-xxxxxxxxxxxxxxxxx"

aws ec2 describe-subnets `
  --region us-east-1 `
  --filters Name=vpc-id,Values=$vpcId `
  --query "Subnets[].{SubnetId:SubnetId,AZ:AvailabilityZone,Cidr:CidrBlock,PublicIP:MapPublicIpOnLaunch}" `
  --output table
```

Setidaknya satu subnet harus ditemukan. Catat apakah
`MapPublicIpOnLaunch` bernilai `true`; pada checkpoint EC2 kita tetap akan
menyatakan kebutuhan public IP secara eksplisit agar intent konfigurasi jelas.

### Tugas B — Ubuntu AMI

Tambahkan data source dengan target address:

```text
data.aws_ami.ubuntu
```

Target image adalah Ubuntu Server 24.04 LTS (Noble), arsitektur `x86_64`, dengan
root storage EBS. Gunakan spesifikasi berikut:

| Atribut/filter | Nilai/tujuan |
|---|---|
| `most_recent` | memilih image terbaru dari semua hasil yang cocok |
| `owners` | account resmi Canonical `099720109477` |
| filter `name` | pola Ubuntu Noble 24.04 server, `amd64`, dan `hvm-ssd-gp3` |
| filter `architecture` | `x86_64` |
| filter `root-device-type` | `ebs` |
| filter `virtualization-type` | `hvm` |

Pola nama image target:

```text
ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-*
```

Tanda `*` mengizinkan bagian tanggal/build berubah ketika Canonical menerbitkan
image baru. `most_recent` kemudian memilih image terbaru yang masih memenuhi
semua filter.

Owner wajib dibatasi ke account Canonical. Filter nama saja tidak cukup karena
account AWS lain dapat membuat AMI dengan nama yang menyerupai image resmi.

Jangan menulis AMI ID secara manual. AMI ID dapat berbeda antar-region dan
berubah saat image baru diterbitkan.

Setelah menulis data source AMI:

```powershell
terraform fmt
terraform validate
terraform plan
terraform console
```

Periksa atribut berikut satu per satu:

```hcl
data.aws_ami.ubuntu.id
data.aws_ami.ubuntu.name
data.aws_ami.ubuntu.architecture
data.aws_ami.ubuntu.root_device_type
data.aws_ami.ubuntu.owner_id
```

Pastikan nama mengandung `ubuntu-noble-24.04-amd64-server`, architecture adalah
`x86_64`, root device adalah `ebs`, dan owner ID sama dengan Canonical.

### Verifikasi

```powershell
terraform fmt
terraform validate
terraform plan
```

Karena checkpoint ini hanya berisi data source, Terraform tidak membuat VPC,
subnet, atau AMI. Hasil akhir plan harus menunjukkan tidak ada perubahan
resource (`No changes`), bukan sejumlah resource untuk ditambahkan.

Sebelum lanjut, jawab empat pemeriksaan ini dari hasil console:

| Pemeriksaan | Sumber jawaban |
|---|---|
| VPC mana yang dipakai? | ID dan CIDR default VPC |
| Subnet mana yang tersedia? | collection subnet IDs yang sudah diurutkan |
| AMI mana yang akan dipakai? | ID dan nama Ubuntu AMI |
| Siapa penerbit AMI? | owner ID Canonical |

Referensi resmi:

- https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/vpc
- https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/subnets
- https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/ami
- https://developer.hashicorp.com/terraform/tutorials/aws-get-started/aws-create

### Kriteria selesai

- Plan hanya membaca data source.
- Default VPC yang dipilih sama dengan hasil AWS CLI pada checkpoint 0.
- Setidaknya satu default subnet ditemukan.
- AMI yang dipilih adalah Ubuntu LTS `x86_64`.
- Plan belum membuat resource.

### Pertanyaan refleksi

1. Apa perbedaan data source dan resource?
2. Mengapa AMI dicari secara dinamis?
3. Apa risiko memakai hasil pertama tanpa filter yang cukup spesifik?

<details>
<summary>Hint checkpoint 2</summary>

Mulai dari VPC, lalu gunakan ID hasilnya sebagai filter subnet. Untuk AMI,
perhatikan owner, nama image, architecture, dan virtualization type.

</details>

---

## Checkpoint 3 — akses SSH dan HTTP

Checkpoint ini membuat AWS key pair, satu Security Group, dan rule minimum.
Belum ada EC2, sehingga belum ada server yang dapat menerima koneksi. Tujuan
checkpoint ini adalah menyiapkan identitas SSH dan kebijakan trafik terlebih
dahulu, lalu membaca perubahan tersebut melalui plan dan state.

### Konsep sebelum menulis

AWS key pair menyimpan public key. Private key tetap berada pada komputer
operator dan akan dipakai oleh SSH/Ansible untuk membuktikan identitas.

Security Group adalah firewall stateful yang dipasang pada network interface
EC2. Rule ingress mengatur koneksi baru yang boleh masuk, sedangkan rule egress
mengatur koneksi baru yang boleh dimulai keluar. Karena stateful, response untuk
koneksi yang sudah diizinkan tidak membutuhkan reverse rule terpisah.

Semua rule dibuat sebagai resource terpisah. Jangan menulis blok `ingress` atau
`egress` inline di dalam `aws_security_group`.

### Resource target

| Terraform address | Fungsi |
|---|---|
| `aws_key_pair.ansible` | menyimpan public key untuk login EC2 |
| `aws_security_group.docker_hosts` | firewall bersama kedua Docker host |
| `aws_vpc_security_group_ingress_rule.ssh` | SSH dari satu public IPv4 operator |
| `aws_vpc_security_group_ingress_rule.http` | HTTP publik untuk demo |
| `aws_vpc_security_group_egress_rule.all` | akses keluar untuk package dan image |

Target plan checkpoint ini adalah lima managed resources. Tiga data source dari
checkpoint sebelumnya tetap hanya membaca AWS.

### Tugas A — key pair

#### A1 — periksa file public key

Pastikan current directory adalah root `demo/terraform-ansible`, lalu periksa
keberadaan file tanpa menampilkan isi private key:

```powershell
Test-Path .local\ssh\terraform-ansible.pub
ssh-keygen -lf .local\ssh\terraform-ansible.pub
```

`Test-Path` harus menghasilkan `True`. Jika file tidak ada, kembali ke
Checkpoint 0. Jangan mengganti variable dengan path private key tanpa suffix
`.pub`.

#### A2 — buat resource key pair

Buat resource dengan address:

```text
aws_key_pair.ansible
```

Spesifikasinya:

| Argumen | Target |
|---|---|
| `key_name` | `demo-terraform-ansible` |
| `public_key` | isi file pada `var.ssh_public_key_path` |

Gunakan fungsi Terraform yang membaca isi file. Argumen `public_key` membutuhkan
isi public key, bukan sekadar string path dan bukan private key.

Tambahkan tag minimum:

```text
Name        = demo-terraform-ansible
Environment = demo
ManagedBy   = Terraform
Project     = terraform-ansible
```

Setelah hanya resource key pair ditambahkan:

```powershell
terraform fmt
terraform validate
terraform plan
```

Plan sementara harus menambahkan satu key pair dan tidak menampilkan material
private key. Jika nama key pair yang sama sudah ada di AWS tetapi tidak berada
di state lab, jangan mengganti nama secara acak. Periksa apakah itu sisa lab lama
yang perlu ditangani terlebih dahulu.

<details>
<summary>Hint tugas A</summary>

Terraform mempunyai fungsi `file()` untuk membaca isi file lokal. Path-nya sudah
tersedia melalui `var.ssh_public_key_path`.

</details>

### Tugas B — Security Group

#### B1 — buat wadah rule

Buat resource dengan address:

```text
aws_security_group.docker_hosts
```

Spesifikasinya:

| Argumen | Target |
|---|---|
| `name` | `demo-terraform-ansible` |
| `description` | jelaskan bahwa SG dipakai Docker hosts lab |
| `vpc_id` | ID dari `data.aws_vpc.default` |

Gunakan tag `Name`, `Environment`, `ManagedBy`, dan `Project` yang konsisten
dengan key pair.

Jangan menulis VPC ID seperti `vpc-xxxx` secara manual. Referensi data source
membentuk implicit dependency dan memastikan Security Group dibuat di VPC yang
sama dengan subnet yang nanti dipakai EC2.

Security Group pada tahap ini adalah wadah kosong. Nama Security Group tidak
otomatis membuka port berdasarkan kata `docker` atau `http`.

#### B2 — plan sementara

Setelah menambahkan Security Group, jalankan:

```powershell
terraform fmt
terraform validate
terraform plan
```

Plan sementara harus menambahkan dua managed resources secara total: key pair
dan Security Group. Belum boleh ada rule atau EC2.

<details>
<summary>Hint tugas B</summary>

Nilai `vpc_id` berasal dari atribut `.id` milik data source default VPC yang
sudah dibuat pada checkpoint sebelumnya.

</details>

### Tugas C — SSH ingress rule

Buat resource dengan address:

```text
aws_vpc_security_group_ingress_rule.ssh
```

Target rule:

| Argumen | Nilai konseptual |
|---|---|
| Security Group | ID `aws_security_group.docker_hosts` |
| Source IPv4 | `var.ssh_allowed_cidr` |
| Protocol | TCP |
| From port | 22 |
| To port | 22 |
| Description | SSH dari public IP operator |

Source harus tetap menggunakan variable `/32`. Jangan menggantinya dengan
`0.0.0.0/0` ketika mengalami masalah koneksi. Jika public IP berubah, perbarui
`terraform.tfvars` dan baca plan perubahan rule.

Dependency yang ingin dibentuk:

```text
var.ssh_allowed_cidr
          |
          v
SSH rule ------> aws_security_group.docker_hosts.id
```

Jalankan format, validate, dan plan. Periksa bahwa port awal dan akhir sama-sama
22 serta source hanya satu IPv4 `/32`.

### Tugas D — HTTP ingress rule

Buat resource dengan address:

```text
aws_vpc_security_group_ingress_rule.http
```

Target rule:

| Argumen | Nilai konseptual |
|---|---|
| Security Group | ID `aws_security_group.docker_hosts` |
| Source IPv4 | seluruh IPv4 internet |
| Protocol | TCP |
| From port | 80 |
| To port | 80 |
| Description | HTTP publik untuk demo |

HTTP sengaja dibuka agar halaman kedua server dapat diuji langsung tanpa ALB.
Ini keputusan scope lab, bukan rekomendasi production. Dalam arsitektur yang
lebih matang, backend seharusnya hanya menerima trafik dari Security Group load
balancer.

Jangan membuka port Docker daemon seperti `2375` atau `2376`. Browser hanya
membutuhkan port HTTP yang dipublikasikan container ke host.

### Tugas E — egress rule

Buat resource dengan address:

```text
aws_vpc_security_group_egress_rule.all
```

Target rule:

| Argumen | Nilai konseptual |
|---|---|
| Security Group | ID `aws_security_group.docker_hosts` |
| Destination IPv4 | seluruh IPv4 internet |
| Protocol | semua protocol |
| Port | tidak dibatasi |
| Description | outbound package dan container image |

Untuk semua protocol, gunakan nilai protocol yang berarti “all”. Jangan mengisi
`from_port` dan `to_port` untuk rule semua protocol.

Egress dibutuhkan karena nanti Ubuntu harus mengambil package dari repository
dan Docker harus menarik image dari registry. Rule egress saja tidak menciptakan
jalur internet; subnet dan route pada default VPC tetap menentukan apakah paket
dapat mencapai Internet Gateway.

### Ringkasan aliran trafik

Setelah kelima resources selesai, relasinya harus terbaca sebagai:

```text
IP operator /32  --TCP 22-->  Docker hosts
Internet         --TCP 80-->  Docker hosts
Docker hosts     --outbound--> package repository dan container registry
```

Tidak ada rule ingress untuk port lain. Tidak ada rule yang mereferensikan CIDR
private laptop seperti `192.168.x.x`.

### Plan dan apply

```powershell
terraform fmt
terraform validate
terraform plan -out=tfplan
terraform show tfplan
```

Target ringkasan:

```text
Plan: 5 to add, 0 to change, 0 to destroy.
```

Sebelum apply, periksa satu per satu:

- tepat satu key pair dibuat dari public key;
- Security Group berada pada default VPC;
- SSH hanya TCP 22 dari `ssh_allowed_cidr`;
- HTTP hanya TCP 80 dari `0.0.0.0/0`;
- egress mengizinkan koneksi keluar;
- tidak ada EC2, VPC, subnet, atau route yang dibuat;
- tidak ada resource checkpoint sebelumnya yang dihancurkan atau diganti.

Apply hanya setelah memastikan SSH tidak memakai `0.0.0.0/0`.

```powershell
terraform apply tfplan
terraform plan
```

Plan terakhir harus menunjukkan `No changes`.

### Verifikasi Terraform

Lihat semua address:

```powershell
terraform state list
```

State dapat menampilkan tiga data source dan lima managed resources. Pastikan
lima address target checkpoint ini tersedia.

Periksa detail tanpa menampilkan private key:

```powershell
terraform state show aws_key_pair.ansible
terraform state show aws_security_group.docker_hosts
terraform state show aws_vpc_security_group_ingress_rule.ssh
terraform state show aws_vpc_security_group_ingress_rule.http
terraform state show aws_vpc_security_group_egress_rule.all
```

Pada key pair, `public_key` mungkin ditampilkan sebagai public material. Itu
bukan private key, tetapi tetap tidak perlu disalin ke chat atau laporan.

### Verifikasi AWS CLI

Periksa key pair:

```powershell
aws ec2 describe-key-pairs `
  --region us-east-1 `
  --key-names demo-terraform-ansible `
  --query "KeyPairs[].{Name:KeyName,Id:KeyPairId,Fingerprint:KeyFingerprint}" `
  --output table
```

Ambil Security Group ID dari state:

```powershell
terraform state show aws_security_group.docker_hosts
```

Salin atribut `id` ke variable PowerShell, lalu periksa rule:

```powershell
$sgId = "sg-xxxxxxxxxxxxxxxxx"

aws ec2 describe-security-group-rules `
  --region us-east-1 `
  --filters Name=group-id,Values=$sgId `
  --query "SecurityGroupRules[].{Egress:IsEgress,Protocol:IpProtocol,From:FromPort,To:ToPort,Cidr:CidrIpv4,Description:Description}" `
  --output table
```

Pastikan tabel menunjukkan tepat tiga rule yang kita kelola: SSH ingress, HTTP
ingress, dan allow-all egress.

### Kriteria selesai

- Lima managed resources berada di state.
- AWS key pair memakai nama dan fingerprint yang dapat diperiksa.
- Security Group berada pada default VPC.
- Port 22 hanya menerima public IPv4 operator `/32`.
- Port 80 menerima HTTP publik untuk demo.
- Egress tersedia untuk instalasi package dan image pull.
- Tidak ada EC2 yang dibuat.
- `terraform plan` terakhir menunjukkan `No changes`.

### Kesalahan umum

| Gejala | Kemungkinan penyebab |
|---|---|
| `InvalidKeyPair.Duplicate` | nama key pair sudah ada di AWS tetapi tidak ada di state |
| `file()` gagal membaca key | current directory atau public-key path salah |
| SSH CIDR ditolak validasi | nilai bukan IPv4 `/32` |
| Security Group masuk VPC salah | `vpc_id` di-hardcode atau referensi keliru |
| Plan membuat EC2 | kamu sudah melompat ke checkpoint berikutnya |
| Plan ingin destroy resource lain | state/backend atau folder kerja salah |

### Pertanyaan refleksi

1. Mengapa kedua server dapat memakai Security Group yang sama?
2. Apakah public IP otomatis membuat semua port EC2 terbuka?
3. Mengapa instalasi package dan image pull membutuhkan egress?
4. Mengapa Terraform hanya mengirim public key ke AWS?
5. Apa hubungan Security Group egress dengan route table subnet?
6. Mengapa `0.0.0.0/0` diterima untuk HTTP demo tetapi ditolak untuk SSH?

Referensi resmi:

- https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/key_pair
- https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/security_group
- https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/vpc_security_group_ingress_rule
- https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/vpc_security_group_egress_rule

---

## Checkpoint 4 — dua EC2 dari satu resource block

Pada tahap ini Terraform membuat dua host kosong. Docker belum boleh diinstal
oleh Terraform atau `user_data`; konfigurasi sistem adalah tugas Ansible.

Checkpoint ini memperkenalkan perbedaan antara:

- satu resource block di konfigurasi;
- dua resource instances di state;
- dua EC2 nyata di AWS.

Terraform akan mengelola keduanya menggunakan key yang stabil: `docker-a` dan
`docker-b`.

### Prasyarat

Checkpoint 3 harus sudah di-apply dan stabil:

```powershell
terraform plan
```

Hasilnya harus `No changes`. Periksa pula bahwa lima managed resources
Checkpoint 3 berada di state:

```powershell
terraform state list
```

Jangan lanjut jika key pair atau Security Group masih hanya berada pada plan dan
belum tersedia di AWS.

### Target server

| Key `for_each` | Terraform address | Tag `Name` | Tag `Role` |
|---|---|---|---|
| `docker-a` | `aws_instance.docker_host["docker-a"]` | `demo-docker-a` | `docker-host` |
| `docker-b` | `aws_instance.docker_host["docker-b"]` | `demo-docker-b` | `docker-host` |

Keduanya memakai:

- Ubuntu AMI dari data source;
- instance type dari variable;
- default subnet;
- public IP;
- AWS key pair checkpoint 3;
- Security Group checkpoint 3;
- IMDSv2 required;
- root volume terenkripsi.

Resource target hanya satu block:

```text
aws_instance.docker_host
```

Namun `for_each` membuat dua instances di bawah address tersebut.

### Konsep `for_each`

`for_each` membutuhkan collection dengan key unik. Pada lab ini, gunakan set
berisi dua nama server:

```text
docker-a
docker-b
```

Simpan collection tersebut sebagai local value dengan nama yang menjelaskan
isinya. Jangan menjadikan daftar server sebagai variable karena jumlah dan nama
server adalah kebijakan tetap lab, bukan input berbeda antar pengguna.

Di dalam resource yang memakai `for_each`:

- `each.key` adalah nama server saat ini;
- `each.value` sama dengan key jika collection-nya berupa set string;
- Terraform memakai key tersebut sebagai identitas state.

Address stabil lebih mudah dipahami daripada index angka:

```text
aws_instance.docker_host["docker-a"]
aws_instance.docker_host["docker-b"]
```

Jika kemudian `docker-b` dihapus dari collection, Terraform hanya merencanakan
destroy untuk instance dengan key `docker-b`. Identitas `docker-a` tidak
bergeser.

<details>
<summary>Hint collection server</summary>

Gunakan `locals` dan fungsi `toset()` untuk menghasilkan set dari dua nama
server. Resource EC2 kemudian mereferensikan local value tersebut melalui
`for_each`.

</details>

### Tugas A — pilih subnet secara stabil

`data.aws_subnets.default.ids` menghasilkan collection subnet IDs. Jangan
langsung mengandalkan elemen “pertama” dari collection yang tidak mempunyai
urutan stabil.

Urutkan IDs terlebih dahulu, kemudian pilih elemen index `0`. Untuk scope lab,
kedua EC2 sengaja memakai subnet yang sama.

Periksa pilihan subnet sebelum menulis EC2:

```powershell
terraform console
```

Di console:

```hcl
sort(data.aws_subnets.default.ids)
sort(data.aws_subnets.default.ids)[0]
```

Catat subnet ID yang terpilih lalu keluar dengan `exit`. Jangan menyalin ID itu
ke `main.tf`; konfigurasi tetap harus memakai expression data source.

### Tugas B — buat resource EC2

Buat satu resource block dengan address dasar:

```text
aws_instance.docker_host
```

Pasang `for_each` pada resource tersebut. Spesifikasi instance:

| Argumen | Sumber nilai | Alasan |
|---|---|---|
| `ami` | ID `data.aws_ami.ubuntu` | tidak hardcode AMI |
| `instance_type` | `var.instance_type` | dapat diubah melalui input |
| `subnet_id` | subnet pertama dari IDs yang diurutkan | pilihan stabil |
| `associate_public_ip_address` | aktif | dapat dijangkau Ansible untuk lab |
| `key_name` | nama `aws_key_pair.ansible` | cocok dengan private key operator |
| `vpc_security_group_ids` | list ID SG Docker hosts | SSH, HTTP, dan egress |

Perhatikan perbedaan bentuk nilai:

- `key_name` membutuhkan nama key pair, bukan seluruh object resource;
- `vpc_security_group_ids` membutuhkan list ID, walaupun hanya satu SG;
- `ami` membutuhkan satu AMI ID;
- `subnet_id` membutuhkan satu subnet ID.

Jangan memakai default Security Group dan jangan menulis ID AWS secara manual.
Referensi antar-resource akan membentuk dependency graph:

```text
data.aws_ami.ubuntu.id --------------------+
data.aws_subnets.default.ids --------------+
aws_key_pair.ansible.key_name -------------+--> aws_instance.docker_host
aws_security_group.docker_hosts.id --------+
var.instance_type -------------------------+
```

Tidak perlu menulis `depends_on`; referensi atribut di atas sudah membentuk
implicit dependencies.

### Tugas C — root volume

Tambahkan satu `root_block_device` pada resource EC2:

| Atribut | Target |
|---|---|
| Encryption | aktif |
| Volume type | `gp3` |
| Volume size | 8 GiB |

Root volume berisi OS dan data Docker lab. Jangan menambahkan EBS volume kedua.
Volume root akan mengikuti lifecycle instance.

Ukuran 8 GiB cukup untuk demo kecil, tetapi tetap periksa pemakaian disk setelah
Docker menarik image. Jangan memakai image atau package yang tidak diperlukan.

### Tugas D — IMDSv2

Tambahkan `metadata_options`:

| Atribut | Target |
|---|---|
| Metadata endpoint | enabled |
| Token | required |

Token required memaksa client menggunakan Instance Metadata Service v2. Tidak
perlu mengubah hop limit untuk lab ini.

### Tugas E — tags dinamis

Kedua server memakai tag tetap:

```text
Environment = demo
ManagedBy   = Terraform
Project     = terraform-ansible
Role        = docker-host
```

Tag `Name` berbeda berdasarkan `each.key`:

```text
docker-a -> demo-docker-a
docker-b -> demo-docker-b
```

Bangun nilai `Name` dari key saat ini. Jangan membuat conditional khusus untuk
server A dan B.

Tags kelak membantu manusia dan dynamic inventory membedakan fungsi instance,
meskipun lab ini tetap memakai inventory manual.

### Larangan `user_data`

Jangan menambahkan:

- `user_data`;
- `remote-exec`;
- `local-exec`;
- perintah instalasi Docker;
- script shell bootstrap.

Jika Docker dipasang oleh Terraform, batas tanggung jawab Terraform dan Ansible
menjadi kabur. Pada checkpoint ini EC2 hanya harus boot sebagai Ubuntu kosong
yang dapat menerima SSH.

### Plan sementara

Setelah resource EC2 lengkap:

```powershell
terraform fmt
terraform validate
terraform plan
```

Plan harus menunjukkan dua address berikut sebagai create:

```text
aws_instance.docker_host["docker-a"]
aws_instance.docker_host["docker-b"]
```

Jika plan hanya menunjukkan satu instance, periksa isi collection `for_each`.
Jika address memakai `[0]` dan `[1]`, berarti kamu memakai `count`, bukan
`for_each`.

### Tugas F — outputs

Lengkapi `outputs.tf` dengan dua outputs berbentuk map.

#### Output public IP

Nama output:

```text
server_public_ips
```

Target bentuk nilai setelah apply:

```text
{
  "docker-a" = "x.x.x.x"
  "docker-b" = "y.y.y.y"
}
```

Bangun map menggunakan `for` expression terhadap resource instances. Key map
adalah nama server dan value adalah atribut public IP masing-masing EC2.

Output ini dipakai untuk mengisi `ansible/inventory.ini` pada Checkpoint 5.

#### Output URL

Nama output:

```text
server_urls
```

Target bentuk nilai:

```text
{
  "docker-a" = "http://x.x.x.x"
  "docker-b" = "http://y.y.y.y"
}
```

Gunakan public IP masing-masing instance dan tambahkan scheme `http://` melalui
string interpolation. URL baru akan menjawab setelah Ansible menjalankan
container pada checkpoint berikutnya.

Jangan output:

- private key;
- isi public key;
- AWS credentials;
- seluruh object `aws_instance`.

Output hanya perlu mengekspos informasi yang benar-benar dikonsumsi langkah
berikutnya.

<details>
<summary>Hint output map</summary>

Iterasi resource map dengan bentuk konseptual `for name, instance in ...`.
Gunakan `name` sebagai key output dan pilih hanya atribut yang dibutuhkan dari
`instance`.

</details>

### Plan dan apply

```powershell
terraform fmt
terraform validate
terraform plan -out=tfplan
terraform show tfplan
```

Jika checkpoint 3 sudah stabil, target ringkasan adalah:

```text
Plan: 2 to add, 0 to change, 0 to destroy.
```

Data source dan outputs tidak menambah angka resource. Sebelum apply, periksa
setiap instance pada saved plan:

- address memakai key `docker-a` atau `docker-b`;
- AMI ID sama dan berasal dari data source Ubuntu;
- instance type sesuai variable;
- subnet ID sama dengan hasil console;
- `associate_public_ip_address = true`;
- key pair adalah `demo-terraform-ansible`;
- Security Group ID berasal dari resource Checkpoint 3;
- root volume encrypted, `gp3`, dan 8 GiB;
- IMDS token required;
- tag Name berbeda dan Role sama;
- tidak ada `user_data` atau provisioner;
- tidak ada resource Checkpoint 3 yang berubah atau diganti.

Setelah plan benar:

```powershell
terraform apply tfplan
terraform plan
terraform output
```

Pembuatan EC2 dapat memerlukan waktu. Jangan menghentikan `terraform apply`
selama AWS masih membuat instance.

### Verifikasi Terraform

Periksa state:

```powershell
terraform state list
```

Pastikan kedua address EC2 tersedia. Karena address mengandung tanda kutip dan
bracket, bungkus address dengan single quote saat memanggil PowerShell:

```powershell
terraform state show 'aws_instance.docker_host["docker-a"]'
terraform state show 'aws_instance.docker_host["docker-b"]'
```

Bandingkan atribut berikut:

| Atribut | Harus sama/berbeda |
|---|---|
| `ami` | sama |
| `instance_type` | sama |
| `subnet_id` | sama untuk scope lab |
| `vpc_security_group_ids` | sama |
| `key_name` | sama |
| `id` | berbeda |
| `private_ip` | berbeda |
| `public_ip` | berbeda |
| tag `Name` | berbeda |

Periksa outputs:

```powershell
terraform output server_public_ips
terraform output server_urls
```

Kedua map harus mempunyai key `docker-a` dan `docker-b`.

### Verifikasi AWS

Gunakan tag Project dan Role agar query tidak mengambil EC2 dari `demo/webapp`:

```powershell
aws ec2 describe-instances `
  --region us-east-1 `
  --filters `
    Name=tag:Project,Values=terraform-ansible `
    Name=tag:Role,Values=docker-host `
    Name=instance-state-name,Values=pending,running `
  --query "Reservations[].Instances[].{Name:Tags[?Key=='Name']|[0].Value,Id:InstanceId,State:State.Name,Type:InstanceType,AZ:Placement.AvailabilityZone,Subnet:SubnetId,PrivateIP:PrivateIpAddress,PublicIP:PublicIpAddress,Key:KeyName}" `
  --output table
```

Pastikan:

- kedua instance berstatus `running`;
- keduanya mempunyai public IP;
- tag Name keduanya berbeda;
- keduanya memakai instance type dan key pair yang benar;
- hasil hanya berisi dua server lab ini.

Status `running` belum berarti OS sudah siap menerima SSH. AWS status checks
dapat membutuhkan waktu tambahan. Periksa:

```powershell
$instanceIds = @(aws ec2 describe-instances `
  --region us-east-1 `
  --filters `
    Name=tag:Project,Values=terraform-ansible `
    Name=tag:Role,Values=docker-host `
    Name=instance-state-name,Values=pending,running `
  --query "Reservations[].Instances[].InstanceId" `
  --output text) -split '\s+'

aws ec2 describe-instance-status `
  --region us-east-1 `
  --include-all-instances `
  --instance-ids $instanceIds `
  --query "InstanceStatuses[].{Id:InstanceId,State:InstanceState.Name,System:SystemStatus.Status,Instance:InstanceStatus.Status}" `
  --output table
```

Target akhirnya adalah system dan instance status `ok` untuk kedua instance.

### Uji jalur port tanpa login

Ambil public IP dari output dan periksa TCP 22 dari PowerShell:

```powershell
Test-NetConnection -ComputerName "PUBLIC_IP_DOCKER_A" -Port 22
Test-NetConnection -ComputerName "PUBLIC_IP_DOCKER_B" -Port 22
```

`TcpTestSucceeded` harus `True` jika public IP operator masih cocok dengan
`ssh_allowed_cidr`. Login SSH dan Ansible dilakukan pada Checkpoint 5.

Port 80 belum diharapkan menjawab karena belum ada web container.

### Kriteria selesai

- Tepat dua EC2 dibuat.
- Terraform address memiliki identitas server yang mudah dibaca.
- `terraform plan` terakhir menunjukkan `No changes`.
- SSH belum harus diuji melalui Terraform.
- Docker belum terpasang oleh konfigurasi Terraform.

### Kesalahan umum

| Gejala | Kemungkinan penyebab |
|---|---|
| Hanya satu EC2 pada plan | collection `for_each` hanya memiliki satu key |
| Address memakai angka | menggunakan `count`, bukan `for_each` |
| Public IP kosong | `associate_public_ip_address` belum aktif atau subnet tidak sesuai |
| Key pair tidak ditemukan | `key_name` tidak mereferensikan resource Checkpoint 3 |
| EC2 memakai default SG | `vpc_security_group_ids` belum diisi dengan SG Docker hosts |
| Terraform ingin replace kedua EC2 | atribut immutable bersama berubah |
| TCP 22 gagal | public IP operator berubah, rule salah, atau instance belum siap |
| URL port 80 gagal | normal sebelum container dideploy oleh Ansible |
| Plan memasang Docker | `user_data` atau provisioner ditambahkan di luar scope |

### Batas biaya

Dua EC2 dan dua root volumes berjalan bersamaan. Eligibility atau kredit akun
tidak menjamin biaya nol. Setelah latihan dan wawancara selesai, destroy lab jika
tidak akan segera digunakan kembali.

### Pertanyaan refleksi

1. Mengapa `for_each` lebih sesuai daripada dua resource block identik?
2. Mengapa server sengaja belum memakai `user_data`?
3. Apa yang terjadi pada address resource jika sebuah nama dihapus dari
   collection `for_each`?
4. Mengapa subnet IDs diurutkan sebelum index `0` dipilih?
5. Mengapa `vpc_security_group_ids` berbentuk list sedangkan `subnet_id` hanya
   satu string?
6. Apa perbedaan EC2 berstatus `running` dengan instance status check `ok`?
7. Mengapa perubahan tag Name dapat berbeda per instance walaupun hanya ada satu
   resource block?
8. Mengapa URL belum menjawab HTTP segera setelah Terraform apply selesai?

Referensi resmi:

- https://developer.hashicorp.com/terraform/language/meta-arguments/for_each
- https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/instance
- https://developer.hashicorp.com/terraform/language/expressions/for
- https://developer.hashicorp.com/terraform/language/values/outputs

---

## Checkpoint 5 — inventory dan koneksi Ansible

Mulai checkpoint ini dari WSL/Linux. Terraform tidak memanggil Ansible melalui
`local-exec`; keduanya dijalankan sebagai langkah terpisah.

Checkpoint ini belum menginstal Docker dan belum mengubah konfigurasi server.
Tujuannya hanya membuktikan rantai koneksi berikut:

```text
Ansible control node (Ubuntu WSL)
        |
        | membaca inventory + private key
        |
        | SSH TCP 22 sebagai user ubuntu
        v
docker-a dan docker-b
        |
        | menjalankan module Python sementara
        v
hasil ping dan facts kembali ke Ansible
```

### Prasyarat EC2

Dari PowerShell, pastikan kedua instance sudah dibuat:

```powershell
terraform output server_public_ips
```

Output harus memiliki key `docker-a` dan `docker-b`. Pastikan status check AWS
sudah `ok`, bukan hanya instance state `running`.

Periksa port SSH dari PowerShell sebelum masuk WSL:

```powershell
Test-NetConnection -ComputerName "PUBLIC_IP_DOCKER_A" -Port 22
Test-NetConnection -ComputerName "PUBLIC_IP_DOCKER_B" -Port 22
```

Ganti placeholder dengan output Terraform. Jika `TcpTestSucceeded` masih
`False`, jangan menyalahkan Ansible karena koneksi TCP dasarnya belum berhasil.

### Tugas A — masuk ke Ubuntu WSL

#### A1 — buka distro yang benar

Dari PowerShell:

```powershell
wsl --list --verbose
wsl
```

Prompt yang diharapkan menyerupai:

```text
isa@DESKTOP-RHAFUJH:~$
```

Jangan memakai distro `docker-desktop`. Konfirmasi distro:

```bash
cat /etc/os-release
```

Hasilnya harus menunjukkan Ubuntu.

#### A2 — masuk ke proyek melalui mount Windows

Di WSL, drive C tersedia di `/mnt/c`. Masuk ke root proyek:

```bash
cd /mnt/c/Users/Tecno/Downloads/terraform/demo/terraform-ansible
pwd
```

Target `pwd`:

```text
/mnt/c/Users/Tecno/Downloads/terraform/demo/terraform-ansible
```

Periksa struktur yang terlihat dari WSL:

```bash
ls -la
ls -la ansible
ls -la .local/ssh
```

Folder tersebut sama dengan folder Windows; WSL hanya menggunakan bentuk path
yang berbeda. Tidak ada salinan proyek kedua.

#### A3 — periksa program yang dibutuhkan

```bash
ansible --version
ansible-playbook --version
ssh -V
```

Jika `ansible: command not found`, instal Ansible pada Ubuntu WSL:

```bash
sudo apt update
sudo apt install -y ansible openssh-client
```

Ulangi pemeriksaan versi setelah instalasi. Ansible hanya perlu dipasang pada
control node WSL, bukan pada kedua EC2.

### Tugas B — pahami tiga nama penting

Sebelum mengisi file, bedakan:

| Nilai | Contoh | Fungsi |
|---|---|---|
| Inventory alias | `docker-a` | nama yang dipakai Ansible dan playbook |
| `ansible_host` | public IP EC2 | alamat jaringan tujuan SSH |
| Remote user | `ubuntu` | user Linux bawaan Ubuntu AMI |

Alias tidak harus sama dengan hostname OS atau tag AWS, tetapi sengaja dibuat
sama dengan key Terraform agar mudah ditelusuri:

```text
Terraform key docker-a -> inventory alias docker-a -> EC2 tag demo-docker-a
Terraform key docker-b -> inventory alias docker-b -> EC2 tag demo-docker-b
```

### Tugas C — buat inventory manual

#### C1 — pindah ke folder Ansible

Dari root proyek di WSL:

```bash
cd ansible
pwd
```

Target path berakhir dengan:

```text
/demo/terraform-ansible/ansible
```

Semua perintah Ansible pada checkpoint ini dijalankan dari folder tersebut.

#### C2 — salin file contoh

```bash
cp inventory.ini.example inventory.ini
```

`inventory.ini` sudah diabaikan oleh `.gitignore`. File contoh tetap menjadi
template, sedangkan file hasil salinan berisi IP aktual milik deployment-mu.

#### C3 — isi group dan hosts

Gunakan satu group bernama `docker_hosts`. Bentuk yang harus dihasilkan:

```ini
[docker_hosts]
docker-a ansible_host=PUBLIC_IP_DOCKER_A
docker-b ansible_host=PUBLIC_IP_DOCKER_B
```

Gunakan IP dari output Terraform:

```text
docker-a -> 100.57.160.64
docker-b -> 34.205.37.110
```

Untuk deployment saat ini, ganti placeholder dengan dua IP tersebut. Jangan
menambahkan `http://`, port `:22`, tanda kutip, atau koma. Inventory membutuhkan
alamat IP saja.

Periksa file:

```bash
cat inventory.ini
```

Inventory tidak menyimpan private key atau password.

### Tugas D — konfigurasikan `ansible.cfg`

Karena perintah dijalankan dari folder `ansible/`, relative path dihitung dari
folder tersebut.

Target konfigurasi:

```ini
[defaults]
inventory = inventory.ini
remote_user = ubuntu
private_key_file = ../.local/ssh/terraform-ansible
host_key_checking = False
interpreter_python = auto_silent

[privilege_escalation]
become = True
```

Arti setiap setting:

| Setting | Fungsi |
|---|---|
| `inventory` | file yang berisi group dan target hosts |
| `remote_user` | user SSH default untuk seluruh host |
| `private_key_file` | private key pasangan public key di AWS |
| `host_key_checking` | dimatikan untuk menghindari prompt lab sementara |
| `interpreter_python` | membiarkan Ansible memilih Python target |
| `become` | mengizinkan task berikutnya memakai sudo |

Relative path key memakai `..` karena:

```text
terraform-ansible/
├── .local/ssh/terraform-ansible
└── ansible/                     <- current directory
```

Dari `ansible/`, naik satu folder dahulu, kemudian masuk `.local/ssh`.

Host key checking dimatikan hanya untuk lab sementara. Production seharusnya
memverifikasi host key agar client tidak diam-diam terhubung ke server palsu.

### Tugas E — pastikan config benar-benar dimuat

Masih dari folder `ansible/`, jalankan:

```bash
ansible --version
```

Cari baris:

```text
config file = .../terraform-ansible/ansible/ansible.cfg
```

Jika tertulis `config file = None`, Ansible tidak memuat file. WSL dapat
menganggap folder pada `/mnt/c` world-writable dan mengabaikan config lokal.
Untuk sesi terminal lab ini, set path secara eksplisit:

```bash
export ANSIBLE_CONFIG="$PWD/ansible.cfg"
ansible --version
```

Periksa kembali baris `config file`. Environment variable hanya berlaku pada
terminal WSL saat ini; jika terminal ditutup, jalankan export tersebut kembali.

Periksa nilai efektif yang berubah dari default:

```bash
ansible-config dump --only-changed
```

Pastikan inventory, remote user, private key, host-key checking, dan become
muncul sesuai konfigurasi.

### Tugas F — periksa pasangan private key

Dari folder `ansible/`:

```bash
ssh-keygen -lf ../.local/ssh/terraform-ansible
ssh-keygen -lf ../.local/ssh/terraform-ansible.pub
```

Fingerprint keduanya harus sama. Jika file tidak ditemukan, periksa current
directory dan penggunaan `..`.

Jangan menjalankan `cat` pada private key dan jangan memasukkannya ke inventory.

### Tugas G — uji SSH manual

Uji satu host terlebih dahulu tanpa Ansible:

```bash
ssh -i ../.local/ssh/terraform-ansible ubuntu@100.57.160.64
```

Jika berhasil, prompt akan berubah menjadi shell EC2. Di dalam server, periksa:

```bash
hostname
whoami
cat /etc/os-release
```

`whoami` harus menghasilkan `ubuntu`. Keluar kembali ke WSL:

```bash
exit
```

Uji host kedua:

```bash
ssh -i ../.local/ssh/terraform-ansible ubuntu@34.205.37.110
```

Jika kedua SSH manual berhasil, network, user, dan key sudah benar. Error yang
tersisa pada langkah Ansible kemungkinan berada pada config atau inventory.

#### Fallback hanya jika permission key ditolak

Jika OpenSSH menampilkan `UNPROTECTED PRIVATE KEY FILE`, barulah salin private
key ke filesystem Linux WSL:

```bash
install -d -m 700 ~/.ssh
install -m 600 ../.local/ssh/terraform-ansible ~/.ssh/terraform-ansible
```

Kemudian ubah `private_key_file` pada `ansible.cfg` menjadi:

```text
~/.ssh/terraform-ansible
```

Jangan melakukan fallback ini jika relative path langsung sudah bekerja.

### Tugas H — validasi inventory

Periksa syntax dan bentuk group tanpa menghubungi EC2:

```bash
ansible-inventory --graph
```

Target bentuk output:

```text
@all:
  |--@ungrouped:
  |--@docker_hosts:
  |  |--docker-a
  |  |--docker-b
```

Lihat resolusi variable untuk satu host:

```bash
ansible-inventory --host docker-a
```

Pastikan `ansible_host` berisi public IP docker-a. Jika group kosong, periksa
header `[docker_hosts]` dan pastikan tidak ada typo pada nama file inventory.

### Tugas I — jalankan Ansible ping

Uji seluruh group:

```bash
ansible docker_hosts -m ansible.builtin.ping
```

Hasil sukses untuk masing-masing host:

```text
docker-a | SUCCESS => {
    "changed": false,
    "ping": "pong"
}
docker-b | SUCCESS => {
    "changed": false,
    "ping": "pong"
}
```

`ansible.builtin.ping` bukan ICMP ping. Module ini membuktikan bahwa Ansible
dapat:

1. membaca inventory;
2. membuka SSH;
3. melakukan autentikasi dengan private key;
4. menemukan Python pada managed host;
5. mengirim dan menjalankan module kecil;
6. menerima hasil JSON.

`changed: false` berarti ping hanya memeriksa koneksi dan tidak mengubah server.

Jika gagal, ulangi dengan verbosity:

```bash
ansible docker_hosts -m ansible.builtin.ping -vvv
```

Jangan memakai `-vvv` pada run normal karena output sangat panjang.

### Tugas J — baca facts

Setelah ping berhasil, minta sebagian facts:

```bash
ansible docker_hosts \
  -m ansible.builtin.setup \
  -a 'filter=ansible_distribution*'
```

Periksa bahwa kedua host melaporkan Ubuntu dan versi distribusi yang sesuai AMI.

Periksa hostname:

```bash
ansible docker_hosts \
  -m ansible.builtin.setup \
  -a 'filter=ansible_hostname'
```

Hostname OS kemungkinan berbeda dari alias inventory. Itu normal: alias adalah
nama di control node, sedangkan fact hostname dibaca dari sistem operasi EC2.

### Troubleshooting berdasarkan error

#### `Connection timed out`

Artinya koneksi TCP tidak mencapai SSH. Periksa:

1. EC2 masih running dan status checks `ok`;
2. public IP inventory sama dengan output Terraform;
3. public IP internet operator masih sama dengan `ssh_allowed_cidr`;
4. SSH ingress rule memakai TCP 22;
5. route dan public IP instance tersedia.

Cek public IP operator dari PowerShell:

```powershell
(Invoke-RestMethod https://checkip.amazonaws.com).Trim()
Select-String ssh_allowed_cidr terraform.tfvars
```

Jika berubah, perbarui `terraform.tfvars`, jalankan plan, periksa bahwa hanya SSH
rule yang berubah, lalu apply perubahan tersebut. Jangan membuka SSH ke
`0.0.0.0/0`.

#### `Permission denied (publickey)`

Network sudah mencapai server, tetapi autentikasi gagal. Periksa:

- remote user harus `ubuntu`;
- private key cocok dengan public key yang dipasang Terraform;
- `private_key_file` menunjuk file tanpa suffix `.pub`;
- inventory tidak menimpa remote user atau key dengan nilai lain.

#### `UNPROTECTED PRIVATE KEY FILE`

OpenSSH menolak permission private key pada mount Windows. Gunakan fallback copy
ke `~/.ssh` yang dijelaskan pada Tugas G.

#### `Could not match supplied host pattern`

Ansible tidak menemukan group/host. Periksa:

- current directory adalah `ansible/`;
- config file dimuat;
- inventory bernama `inventory.ini`;
- group ditulis tepat `[docker_hosts]`.

#### `The module failed to execute correctly` atau Python tidak ditemukan

SSH berhasil tetapi module tidak dapat berjalan. Periksa facts dan keberadaan
Python pada Ubuntu. AMI target seharusnya menyediakan Python 3 untuk kebutuhan
module dasar.

#### Satu host sukses, satu host gagal

Konfigurasi global kemungkinan benar. Bandingkan public IP, alias, AWS status
check, dan hasil SSH manual khusus host yang gagal.

### Kriteria selesai

- Perintah dijalankan dari Ubuntu WSL, bukan `docker-desktop` atau PowerShell.
- `ansible --version` menunjukkan `ansible.cfg` proyek.
- Inventory graph menunjukkan group `docker_hosts` dengan dua host.
- Fingerprint private dan public key sama.
- SSH manual berhasil ke kedua public IP sebagai user `ubuntu`.
- Ansible ping menghasilkan `SUCCESS` dan `pong` pada kedua host.
- Facts menunjukkan Ubuntu pada kedua host.
- Belum ada Docker, package, file aplikasi, atau container yang dipasang.
- Tidak ada SSH rule `0.0.0.0/0`.

### Pertanyaan refleksi

1. Apa perbedaan inventory alias dengan `ansible_host`?
2. Mengapa remote user untuk AMI ini adalah `ubuntu`?
3. Mengapa `ansible.builtin.ping` bukan ICMP ping biasa?
4. Apa saja yang sudah terbukti ketika Ansible ping menghasilkan `pong`?
5. Mengapa SSH manual diuji sebelum Ansible ping?
6. Mengapa inventory manual cukup untuk dua host tetapi kurang cocok untuk Auto
   Scaling Group?
7. Mengapa private key tidak disimpan langsung di inventory?
8. Apa perbedaan hostname fact dengan alias inventory?

Referensi resmi:

- https://docs.ansible.com/ansible/latest/inventory_guide/intro_inventory.html
- https://docs.ansible.com/ansible/latest/reference_appendices/config.html
- https://docs.ansible.com/ansible/latest/collections/ansible/builtin/ping_module.html
- https://docs.ansible.com/ansible/latest/collections/ansible/builtin/setup_module.html
- https://docs.ansible.com/ansible/latest/cli/ansible-inventory.html

---

## Checkpoint 6 — konfigurasi dasar dan Docker

Lengkapi `site.yml` secara bertahap. Jangan langsung menulis seluruh playbook.
Setelah dua atau tiga task, jalankan syntax check dan playbook.

Checkpoint ini mulai mengubah managed hosts. Target akhirnya:

```text
Ubuntu EC2
├── package docker.io       installed
├── package python3-docker  installed
├── service docker          running + enabled
└── user ubuntu             anggota group docker
```

Belum ada web content dan belum ada container. Halaman serta Nginx baru dibuat
pada Checkpoint 7.

### Jalur pemula — copy, jalankan, lalu pahami

Ikuti bagian ini dahulu. Penjelasan panjang di bawahnya bersifat opsional dan
dapat dibaca setelah playbook berhasil.

#### 1. Masuk ke folder Ansible

Dari Ubuntu WSL:

```bash
cd /mnt/c/Users/Tecno/Downloads/terraform/demo/terraform-ansible/ansible
export ANSIBLE_CONFIG="$PWD/ansible.cfg"
ansible docker_hosts -m ansible.builtin.ping
```

Jangan lanjut jika salah satu host belum menghasilkan `pong`.

#### 2. Isi `site.yml`

Buka file `ansible/site.yml` dari editor Windows atau jalankan:

```bash
nano site.yml
```

Hapus isi lamanya, lalu salin seluruh YAML berikut:

```yaml
---
- name: Configure Docker hosts
  hosts: docker_hosts
  become: true
  gather_facts: true

  tasks:
    - name: Install Docker and Python Docker SDK
      ansible.builtin.apt:
        name:
          - docker.io
          - python3-docker
        state: present
        update_cache: true
        cache_valid_time: 3600

    - name: Ensure Docker is running and enabled
      ansible.builtin.service:
        name: docker
        state: started
        enabled: true

    - name: Add Ubuntu user to Docker group
      ansible.builtin.user:
        name: ubuntu
        groups:
          - docker
        append: true
```

Jika memakai `nano`, simpan dengan `Ctrl+O`, tekan `Enter`, lalu keluar dengan
`Ctrl+X`.

Jangan tambahkan container pada checkpoint ini.

#### 3. Periksa sebelum menjalankan

Salin dan jalankan:

```bash
ansible-playbook --syntax-check site.yml
ansible-playbook --list-hosts site.yml
```

Target syntax check:

```text
playbook: site.yml
```

Target list hosts harus memuat:

```text
docker-a
docker-b
```

Jangan memakai `--check` pada run pertama versi pemula ini. Group `docker` baru
dibuat ketika package benar-benar terpasang, sehingga task user dapat gagal pada
check mode walaupun playbook sebenarnya benar.

#### 4. Jalankan playbook

```bash
ansible-playbook site.yml
```

Run pertama akan membutuhkan waktu karena kedua EC2 mengunduh package. Target
recap:

```text
docker-a : ok=... changed=... unreachable=0 failed=0
docker-b : ok=... changed=... unreachable=0 failed=0
```

Nilai `changed` lebih dari nol normal pada run pertama.

#### 5. Verifikasi hasil

Periksa versi Docker:

```bash
ansible docker_hosts -b -m ansible.builtin.command -a 'docker --version'
```

Periksa service sedang berjalan:

```bash
ansible docker_hosts -b -m ansible.builtin.command -a 'systemctl is-active docker'
```

Kedua host harus menghasilkan `active`.

Periksa service aktif saat boot:

```bash
ansible docker_hosts -b -m ansible.builtin.command -a 'systemctl is-enabled docker'
```

Kedua host harus menghasilkan `enabled`.

Periksa group user:

```bash
ansible docker_hosts -m ansible.builtin.command -a 'id ubuntu'
```

Output kedua host harus memuat group `docker`.

Pastikan belum ada container:

```bash
ansible docker_hosts -b -m ansible.builtin.command -a 'docker ps -a'
```

Hanya header tabel yang diharapkan.

#### 6. Jalankan untuk kedua kalinya

```bash
ansible-playbook site.yml
```

Target run kedua:

```text
unreachable=0
failed=0
changed=0
```

`changed=0` berarti kondisi server sudah sesuai sehingga Ansible tidak
mengulangi instalasi atau perubahan yang tidak diperlukan.

#### 7. Pahami isi playbook

| Bagian | Arti sederhana |
|---|---|
| `hosts: docker_hosts` | jalankan pada docker-a dan docker-b |
| `become: true` | gunakan sudo untuk task sistem |
| `gather_facts: true` | baca informasi OS sebelum task |
| `apt` | pastikan dua package sudah terpasang |
| `state: present` | instal jika belum ada, jangan instal ulang jika sudah ada |
| `service` | pastikan Docker hidup sekarang dan setelah reboot |
| `user` | tambahkan user Ubuntu ke group Docker |
| `append: true` | jangan menghapus membership group lama |

Alur sederhananya:

```text
Install package -> start Docker -> beri akses user -> verifikasi
```

<details>
<summary>Penjelasan lebih dalam dan troubleshooting Checkpoint 6</summary>

### Prasyarat koneksi

Dari Ubuntu WSL, masuk ke folder Ansible dan pastikan config dimuat:

```bash
cd /mnt/c/Users/Tecno/Downloads/terraform/demo/terraform-ansible/ansible
export ANSIBLE_CONFIG="$PWD/ansible.cfg"
ansible --version
```

Baris `config file` harus menunjuk `ansible.cfg` proyek. Kemudian buktikan kedua
host masih dapat dijangkau:

```bash
ansible docker_hosts -m ansible.builtin.ping
```

Jangan lanjut sebelum keduanya menghasilkan `SUCCESS` dan `pong`.

### Keputusan scope

Untuk lab satu hari, gunakan package Docker yang tersedia pada repository
Ubuntu. Jangan menambahkan repository resmi Docker, GPG key, atau Docker Compose.

Nama package dan service untuk lab ini:

| Komponen | Nama pada Ubuntu | Lokasi instalasi |
|---|---|---|
| Docker Engine | `docker.io` | kedua EC2 |
| Python Docker SDK | `python3-docker` | kedua EC2 |
| Docker service | `docker` | kedua EC2 |

`python3-docker` bukan Docker Engine. Package itu menyediakan library Python
yang kelak dipakai module `community.docker` untuk berkomunikasi dengan Docker
daemon.

Module `ansible.builtin.apt`, `service`, dan `user` sudah termasuk Ansible Core
pada WSL. Ketiganya tidak perlu ditambahkan ke `requirements.yml`.

Collection `community.docker` digunakan pada Checkpoint 7. Dependency control
node tersebut akan dicatat di `requirements.yml` sebelum module container
dipakai.

### Anatomi minimum playbook

File `site.yml` dimulai dengan YAML document marker `---`, kemudian satu play.
Sebuah play menghubungkan target hosts dengan daftar tasks:

```text
site.yml
└── play: Configure Docker hosts
    ├── hosts: docker_hosts
    ├── become: true
    ├── gather_facts: true
    └── tasks
        ├── install packages
        ├── start/enable Docker
        └── manage user group
```

Perhatikan indentation YAML. `hosts`, `become`, `gather_facts`, dan `tasks`
berada pada level play yang sama. Setiap task adalah elemen list di bawah
`tasks` dan mempunyai `name` serta satu module.

### Tugas A — play dan privilege

Lengkapi bagian play dengan target berikut:

| Play attribute | Target | Alasan |
|---|---|---|
| `name` | menjelaskan konfigurasi Docker hosts | output mudah dibaca |
| `hosts` | `docker_hosts` | hanya dua EC2 inventory |
| `gather_facts` | aktif | mengenali OS dan facts host |
| `become` | aktif | package/service membutuhkan root |

`become: true` meminta Ansible memakai privilege escalation, pada Ubuntu melalui
`sudo`. Ini berbeda dengan login SSH sebagai root: koneksi tetap memakai user
`ubuntu`, lalu hanya task yang membutuhkan privilege dijalankan sebagai root.

Jangan menulis password sudo di playbook. User Ubuntu pada AMI cloud umumnya
telah dikonfigurasi untuk sudo tanpa password.

Setelah hanya kerangka play ditulis:

```bash
ansible-playbook --syntax-check site.yml
ansible-playbook --list-hosts site.yml
```

`--list-hosts` harus menampilkan `docker-a` dan `docker-b`. Jika nol host,
periksa nilai `hosts` dan nama group inventory.

### Tugas B — package

#### B1 — pilih module package manager

Karena managed hosts adalah Ubuntu, gunakan module APT built-in. Jangan memakai:

- `shell: apt install ...`;
- `command: apt-get install ...`;
- installer `curl | sh`;
- repository Docker tambahan.

Module APT dapat membaca current state package dan hanya mengubah host ketika
desired state belum terpenuhi.

#### B2 — definisikan desired state

Buat satu task package untuk memastikan dua package berikut tersedia:

- Docker engine dari repository Ubuntu;
- Python Docker SDK.

Target parameter konseptual:

| Parameter | Nilai/tujuan |
|---|---|
| `name` | list `docker.io` dan `python3-docker` |
| `state` | package harus terpasang |
| `update_cache` | refresh metadata APT |
| `cache_valid_time` | hindari refresh berulang dalam waktu singkat |

Gunakan `state: present`, bukan `latest`. `present` memenuhi kebutuhan lab tanpa
memaksa upgrade package setiap run dan membuat hasil lebih mudah diprediksi.

`cache_valid_time` dapat menggunakan nilai seperti 3600 detik agar cache yang
masih baru tidak diperbarui lagi pada run kedua.

#### B3 — syntax dan check mode

Setelah task package ditulis:

```bash
ansible-playbook --syntax-check site.yml
ansible-playbook --check --diff site.yml
```

Check mode memprediksi perubahan tanpa sengaja menjadi jaminan sempurna. Module
yang berinteraksi dengan package manager dapat memiliki keterbatasan prediksi,
tetapi output-nya membantu memeriksa target host dan package sebelum run nyata.

Jangan menjalankan check mode dengan asumsi package benar-benar sudah terpasang.

<details>
<summary>Hint task package</summary>

Cari parameter `name`, `state`, `update_cache`, dan `cache_valid_time` pada
module `ansible.builtin.apt`. Parameter `name` dapat menerima list package.

</details>

### Tugas C — service dan user

#### C1 — kelola service Docker

Buat task menggunakan module service built-in. Target:

| Parameter | Nilai | Makna |
|---|---|---|
| `name` | `docker` | nama unit service |
| `state` | started | proses harus berjalan sekarang |
| `enabled` | true | service otomatis start setelah reboot |

`started` dan `enabled` menyelesaikan dua kebutuhan berbeda. Instance dapat
memiliki service running tetapi disabled, atau enabled tetapi sedang stopped.

Task service diletakkan setelah package karena unit `docker.service` belum ada
sebelum package Docker terpasang.

#### C2 — kelola membership group

Buat task user untuk menambahkan remote user `ubuntu` ke group `docker`.

Target parameter:

| Parameter | Nilai/tujuan |
|---|---|
| `name` | `ubuntu` |
| `groups` | group `docker` |
| `append` | true |

`append: true` penting agar group lama milik user tidak diganti. Tanpa append,
Ansible dapat menjadikan daftar yang diberikan sebagai keseluruhan supplementary
groups dan menghapus membership lain.

Membership group baru berlaku pada sesi login baru. Playbook tetap memakai
`become: true`, sehingga task Docker berikutnya tidak bergantung pada refresh
group session. Jika nanti ingin menjalankan `docker` manual sebagai `ubuntu`,
buat koneksi SSH baru.

Group `docker` memberi kemampuan yang secara praktis setara dengan akses root
melalui Docker daemon. Penambahan ini diterima untuk lab, tetapi harus dianggap
sebagai keputusan keamanan pada production.

Urutan task akhir checkpoint:

```text
1. Install docker.io dan python3-docker
2. Ensure docker service started + enabled
3. Add ubuntu to docker group with append
```

<details>
<summary>Hint service dan user</summary>

Gunakan `ansible.builtin.service` untuk service dan `ansible.builtin.user` untuk
membership. Pada module user, baca perbedaan `groups` dan `append`.

</details>

### Tugas D — jalankan playbook pertama kali

#### D1 — periksa target dan perubahan

```bash
ansible-playbook --syntax-check site.yml
ansible-playbook --list-hosts site.yml
```

Pastikan dua host terdaftar dan tidak ada task untuk Nginx, web content, atau
container. Check mode penuh sebelum instalasi sengaja dilewati karena group
`docker` belum tersedia sampai package benar-benar dipasang.

#### D2 — run nyata

```bash
ansible-playbook site.yml
```

Run pertama diperkirakan menghasilkan beberapa `changed` pada setiap host:

- package diinstal;
- service dipastikan aktif;
- membership user diperbarui.

Itu normal karena current state awal belum sama dengan desired state.

Perhatikan recap:

```text
docker-a : ok=... changed=... unreachable=0 failed=0
docker-b : ok=... changed=... unreachable=0 failed=0
```

Kriteria wajib pada run pertama adalah `unreachable=0` dan `failed=0` untuk
kedua host.

### Tugas E — verifikasi hasil

Verifikasi bukan hanya membaca recap. Buktikan package, service, group, dan
Docker daemon pada kedua hosts.

#### E1 — versi Docker

```bash
ansible docker_hosts \
  -b \
  -m ansible.builtin.command \
  -a 'docker --version'
```

`command` diterima untuk verifikasi read-only. Kita menghindarinya untuk
menyatakan desired state, bukan melarang semua penggunaan command.

#### E2 — service aktif

```bash
ansible docker_hosts \
  -b \
  -m ansible.builtin.command \
  -a 'systemctl is-active docker'
```

Kedua host harus menghasilkan `active`.

#### E3 — service enabled

```bash
ansible docker_hosts \
  -b \
  -m ansible.builtin.command \
  -a 'systemctl is-enabled docker'
```

Kedua host harus menghasilkan `enabled`.

#### E4 — membership user

```bash
ansible docker_hosts \
  -m ansible.builtin.command \
  -a 'id ubuntu'
```

Output harus memuat group `docker` tanpa menghilangkan group lama user.

#### E5 — Docker daemon dapat dijangkau

```bash
ansible docker_hosts \
  -b \
  -m ansible.builtin.command \
  -a 'docker info'
```

Command harus berhasil pada kedua host. Beberapa bagian output berbeda antar
instance dan itu normal.

#### E6 — belum ada aplikasi

```bash
ansible docker_hosts \
  -b \
  -m ansible.builtin.command \
  -a 'docker ps -a'
```

Header tabel boleh tampil, tetapi belum boleh ada container aplikasi. Jika sudah
ada, berarti scope Checkpoint 7 telah tercampur.

### Tugas F — uji idempotensi sementara

Jalankan playbook untuk kedua kalinya tanpa mengubah input:

```bash
ansible-playbook site.yml
```

Target ideal:

```text
failed=0
unreachable=0
changed=0
```

Package sudah present, service sudah started/enabled, dan user sudah berada pada
group Docker sehingga tidak ada perubahan baru yang diperlukan.

Jika task update cache masih melaporkan changed setiap run, periksa penggunaan
`cache_valid_time`. Jangan menyembunyikan perubahan dengan `changed_when: false`
sebelum memahami penyebabnya.

Idempotensi final seluruh playbook baru diuji lagi setelah container ditambahkan
pada Checkpoint 7 dan 8.

### Troubleshooting

#### APT gagal timeout atau resolve DNS

Kemungkinan managed host tidak dapat mencapai internet. Periksa:

- Security Group egress;
- public IP instance;
- default subnet route ke Internet Gateway;
- DNS resolution pada instance.

Jangan menyelesaikan masalah dengan mengubah SSH ingress.

#### `Could not get lock /var/lib/dpkg/lock-frontend`

Ubuntu mungkin sedang menjalankan package update otomatis setelah boot. Tunggu
sebentar lalu ulangi playbook. Jangan menghapus lock file secara paksa selama
proses package manager masih aktif.

#### `sudo: a password is required`

Ansible berhasil login tetapi privilege escalation gagal. Periksa remote user
dan konfigurasi `become`. AMI Ubuntu cloud seharusnya menyediakan sudo tanpa
password untuk user `ubuntu`.

#### `Could not find the requested service docker`

Task service berjalan sebelum package terpasang, nama service salah, atau task
package gagal. Periksa urutan task dan recap sebelumnya.

#### `docker: command not found`

Package Docker belum berhasil terpasang atau command dijalankan pada host/group
yang salah. Periksa task package dan gunakan `--limit` hanya jika sengaja.

#### User belum dapat menjalankan Docker tanpa sudo

Membership group hanya berlaku pada sesi login baru. Tutup koneksi SSH lama dan
buka kembali. Playbook dengan `become: true` tidak harus menunggu refresh sesi.

#### Satu host gagal, satu host sukses

Bandingkan output task pertama yang gagal, konektivitas outbound, ruang disk,
dan status package manager pada host tersebut. Jangan rerun hanya host sukses.

</details>

### Kriteria selesai

- Docker terpasang pada kedua server.
- `python3-docker` terpasang pada kedua server.
- Service Docker `active` dan `enabled`.
- User `ubuntu` tetap memiliki group lama dan mendapat group `docker`.
- `docker info` berhasil pada kedua server.
- Belum ada container aplikasi.
- Playbook tidak menggunakan installer `curl | sh`.
- Task package, service, dan user memakai module desired-state.
- Run kedua menghasilkan `failed=0`, `unreachable=0`, dan idealnya `changed=0`.

### Pertanyaan refleksi

1. Mengapa instalasi Docker ditempatkan di Ansible, bukan Terraform?
2. Apa perbedaan `running` dan `enabled` pada sebuah service?
3. Mengapa `shell` sebaiknya tidak menjadi pilihan pertama?
4. Mengapa package memakai `state: present`, bukan selalu `latest`?
5. Apa fungsi `become` jika koneksi SSH tetap menggunakan user `ubuntu`?
6. Mengapa `append: true` penting saat mengubah membership group?
7. Mengapa group `docker` perlu dianggap mempunyai risiko setara akses root?
8. Mengapa `changed` pada run pertama normal tetapi pada run kedua perlu
   diperiksa?

Referensi resmi:

- https://docs.ansible.com/ansible/latest/playbook_guide/playbooks_intro.html
- https://docs.ansible.com/ansible/latest/collections/ansible/builtin/apt_module.html
- https://docs.ansible.com/ansible/latest/collections/ansible/builtin/service_module.html
- https://docs.ansible.com/ansible/latest/collections/ansible/builtin/user_module.html
- https://docs.ansible.com/ansible/latest/playbook_guide/playbooks_privilege_escalation.html
- https://docs.ansible.com/ansible/latest/playbook_guide/playbooks_checkmode.html

---

## Checkpoint 7 — deploy web container

Checkpoint ini menambahkan halaman server-specific dan satu container web pada
setiap host.

Target akhir:

```text
Internet / browser
      |
      | HTTP :80
      +----------------------+----------------------+
      |                                             |
      v                                             v
docker-a                                        docker-b
/opt/interview-web/index.html                  /opt/interview-web/index.html
      | read-only mount                             | read-only mount
      v                                             v
Nginx container                                 Nginx container
```

### Jalur pemula — copy, jalankan, lalu pahami

Ikuti langkah 1–8 secara berurutan. Bagian teori dan troubleshooting yang lebih
panjang tersedia setelahnya.

#### 1. Pastikan Checkpoint 6 selesai

Dari folder `ansible/` pada Ubuntu WSL:

```bash
export ANSIBLE_CONFIG="$PWD/ansible.cfg"
ansible docker_hosts -m ansible.builtin.ping
ansible docker_hosts -b -m ansible.builtin.command -a 'docker --version'
```

Kedua host harus menghasilkan `pong` dan versi Docker.

#### 2. Matikan SSH multiplexing untuk lab ini

Environment WSL ini sebelumnya macet ketika Ansible memakai connection socket
lama. Tambahkan blok berikut pada bagian akhir `ansible.cfg`:

```ini
[ssh_connection]
ssh_args = -o ControlMaster=no -o ControlPersist=no -o ControlPath=none
```

Hapus socket sementara yang mungkin masih tersisa:

```bash
rm -f ~/.ansible/cp/*
```

Periksa konfigurasi efektif:

```bash
ansible-config dump -t all --only-changed |
  grep -iE 'ssh_args|private_key|remote_user'
```

#### 3. Isi `requirements.yml`

Buka file:

```bash
nano requirements.yml
```

Ganti seluruh isinya dengan:

```yaml
---
collections:
  - name: community.docker
    version: ">=4.0.0,<6.0.0"
```

Simpan dengan `Ctrl+O`, `Enter`, lalu keluar dengan `Ctrl+X`.

Install collection pada Ubuntu WSL:

```bash
ansible-galaxy collection install -r requirements.yml
```

Verifikasi:

```bash
ansible-galaxy collection list community.docker
```

`community.docker` dipasang pada control node WSL. Ini berbeda dari package
`python3-docker` yang sudah dipasang pada kedua EC2.

#### 4. Isi template halaman

Buka:

```bash
nano templates/index.html.j2
```

Ganti seluruh isinya dengan:

```html
<!doctype html>
<html lang="en">
  <head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <title>Terraform, Ansible, and Docker Demo</title>
  </head>
  <body>
    <h1>Terraform, Ansible, and Docker</h1>
    <p>Inventory host: <strong>{{ inventory_hostname }}</strong></p>
    <p>Operating system host: <strong>{{ ansible_hostname }}</strong></p>
    <p>Configured idempotently by Ansible.</p>
  </body>
</html>
```

Variabel `inventory_hostname` menghasilkan alias `docker-a` atau `docker-b`.
Variabel `ansible_hostname` berasal dari facts sistem operasi.

#### 5. Ganti `site.yml` dengan versi lengkap

Buka:

```bash
nano site.yml
```

Ganti seluruh isinya dengan YAML berikut. Bagian Checkpoint 6 tetap ada, lalu
lima task baru ditambahkan di bawahnya:

```yaml
---
- name: Configure Docker hosts
  hosts: docker_hosts
  become: true
  gather_facts: true

  vars:
    web_container_name: interview-web
    web_image: nginx:stable-alpine
    web_root: /opt/interview-web

  tasks:
    - name: Install Docker and Python Docker SDK
      ansible.builtin.apt:
        name:
          - docker.io
          - python3-docker
        state: present
        update_cache: true
        cache_valid_time: 3600

    - name: Ensure Docker is running and enabled
      ansible.builtin.service:
        name: docker
        state: started
        enabled: true

    - name: Add Ubuntu user to Docker group
      ansible.builtin.user:
        name: ubuntu
        groups:
          - docker
        append: true

    - name: Create web content directory
      ansible.builtin.file:
        path: "{{ web_root }}"
        state: directory
        owner: root
        group: root
        mode: "0755"

    - name: Render server-specific home page
      ansible.builtin.template:
        src: templates/index.html.j2
        dest: "{{ web_root }}/index.html"
        owner: root
        group: root
        mode: "0644"

    - name: Run Nginx container
      community.docker.docker_container:
        name: "{{ web_container_name }}"
        image: "{{ web_image }}"
        pull: missing
        state: started
        restart_policy: unless-stopped
        published_ports:
          - "80:80"
        volumes:
          - "{{ web_root }}/index.html:/usr/share/nginx/html/index.html:ro"

    - name: Verify local HTTP endpoint
      ansible.builtin.uri:
        url: http://127.0.0.1/
        status_code: 200
        return_content: true
      register: web_health
      until: web_health.status == 200
      retries: 10
      delay: 2
      changed_when: false

    - name: Show HTTP verification result
      ansible.builtin.debug:
        msg: "{{ inventory_hostname }} returned HTTP {{ web_health.status }}"
```

#### 6. Periksa dan jalankan

Syntax check:

```bash
ansible-playbook --syntax-check site.yml
```

Pastikan dua host menjadi target:

```bash
ansible-playbook --list-hosts site.yml
```

Jalankan deployment:

```bash
ansible-playbook site.yml
```

Run pertama akan menarik image Nginx. Tunggu beberapa menit jika task container
belum selesai, tetapi `nginx:stable-alpine` jauh lebih kecil daripada instalasi
Docker sebelumnya.

Target recap:

```text
docker-a : ok=... changed=... unreachable=0 failed=0
docker-b : ok=... changed=... unreachable=0 failed=0
```

Task terakhir harus menampilkan HTTP `200` untuk kedua host.

#### 7. Verifikasi container dan halaman

Periksa container:

```bash
ansible docker_hosts \
  -b \
  -m ansible.builtin.command \
  -a 'docker ps --filter name=interview-web'
```

Kedua host harus menampilkan container bernama `interview-web` dengan port
`0.0.0.0:80->80/tcp`.

Uji halaman dari WSL:

```bash
curl http://100.57.160.64
curl http://34.205.37.110
```

Halaman pertama harus menampilkan `docker-a`, sedangkan halaman kedua
menampilkan `docker-b`.

Dari PowerShell, alternatifnya:

```powershell
Invoke-WebRequest http://100.57.160.64 -UseBasicParsing |
  Select-Object -ExpandProperty Content

Invoke-WebRequest http://34.205.37.110 -UseBasicParsing |
  Select-Object -ExpandProperty Content
```

Kamu juga dapat membuka URL berikut di browser:

```text
http://100.57.160.64
http://34.205.37.110
```

#### 8. Buktikan idempotensi

Tanpa mengubah file, jalankan lagi:

```bash
ansible-playbook site.yml
```

Target:

```text
unreachable=0
failed=0
changed=0
```

Kemudian ubah satu kalimat di `templates/index.html.j2` dan jalankan kembali.
Task template boleh melaporkan `changed`, tetapi container tidak perlu dibuat
duplikat. Refresh browser untuk melihat teks baru.

### Penjelasan sederhana

| Bagian | Arti |
|---|---|
| `vars` | nilai yang dipakai ulang oleh beberapa task |
| `file` | memastikan direktori web tersedia |
| `template` | mengubah Jinja template menjadi HTML per host |
| `docker_container` | memastikan container berada pada desired state |
| `published_ports` | menghubungkan port host 80 ke container 80 |
| `volumes` | memasang HTML host ke dalam container |
| suffix `:ro` | container hanya boleh membaca file |
| `uri` | meminta halaman dari dalam EC2 dan mengharapkan HTTP 200 |
| `register` | menyimpan hasil task ke variable `web_health` |
| `until/retries/delay` | mencoba ulang ketika container belum siap |
| `changed_when: false` | health check hanya membaca, tidak mengubah host |

Alur deployment:

```text
Create directory
      ↓
Render HTML dengan identitas host
      ↓
Pull image jika belum tersedia
      ↓
Run satu Nginx container
      ↓
Request localhost dan tunggu HTTP 200
```

<details>
<summary>Penjelasan lebih dalam dan troubleshooting Checkpoint 7</summary>

### Mengapa memakai template

File `.j2` dirender terpisah pada setiap managed host. Template yang sama dapat
menghasilkan isi berbeda karena `inventory_hostname` dan `ansible_hostname`
berbeda.

Jika file statis yang sama disalin ke kedua host, halaman tidak dapat
membuktikan server mana yang sedang dibuka.

### Mengapa memakai module Docker

Command `docker run` bersifat imperatif: setiap eksekusi meminta Docker membuat
container. Run kedua dapat gagal karena nama sudah dipakai atau membuat resource
duplikat.

Module `community.docker.docker_container` membandingkan konfigurasi container
saat ini dengan desired state. Jika sudah sesuai, task menghasilkan `ok`.

### Image dan pull policy

Image `nginx:stable-alpine` dipilih karena kecil dan cukup untuk demo. Nilai
`pull: missing` berarti image hanya ditarik ketika belum tersedia secara lokal.
Ini membantu run kedua tetap cepat.

Tag image masih mutable. Pada production, image sebaiknya dipin ke versi atau
digest yang diuji agar deployment lebih deterministik.

### Bind mount read-only

Mapping:

```text
/opt/interview-web/index.html
        -> /usr/share/nginx/html/index.html:ro
```

membuat Nginx membaca halaman hasil Ansible. Suffix `:ro` mencegah proses di
dalam container mengubah source file pada host.

Karena file di-bind mount, perubahan template langsung terlihat oleh Nginx tanpa
membuat image baru dan tanpa restart container.

### Hubungan port dan Security Group

Docker memublikasikan:

```text
host port 80 -> container port 80
```

Security Group Checkpoint 3 mengizinkan TCP 80 dari internet. Keduanya harus
benar:

```text
Security Group membuka jalur
Docker port mapping menyediakan listener
Nginx menjawab HTTP
```

Security Group terbuka tanpa container hanya menghasilkan koneksi gagal. Begitu
pula container berjalan tanpa Security Group ingress tidak dapat dibuka dari
laptop.

### Troubleshooting

#### `couldn't resolve module/action community.docker.docker_container`

Collection belum terpasang atau tidak ditemukan:

```bash
ansible-galaxy collection install -r requirements.yml
ansible-galaxy collection list community.docker
```

#### Docker task lama atau image pull gagal

Periksa outbound dan daemon:

```bash
ansible docker_hosts -b -m ansible.builtin.command -a 'docker info'
ansible docker_hosts -b -m ansible.builtin.command -a 'docker images'
```

#### `port is already allocated`

Ada proses atau container lain memakai port 80:

```bash
ansible docker_hosts -b -m ansible.builtin.command -a 'docker ps -a'
ansible docker_hosts -b -m ansible.builtin.command -a 'ss -lntp'
```

Jangan mengganti port secara acak sebelum mengetahui pemilik port 80.

#### Health check tetap gagal

Periksa status dan log container:

```bash
ansible docker_hosts -b -m ansible.builtin.command -a 'docker ps -a'
ansible docker_hosts -b -m ansible.builtin.command -a 'docker logs interview-web'
```

#### Localhost berhasil tetapi public IP gagal

Container dan Nginx sehat. Periksa Security Group HTTP rule, public IP, dan
route. Jangan mengubah konfigurasi container jika `http://127.0.0.1/` sudah
menghasilkan 200.

#### Halaman kedua host terlihat sama

Periksa template, destination file, dan hasil render:

```bash
ansible docker_hosts -b -m ansible.builtin.command -a 'grep "Inventory host" /opt/interview-web/index.html'
```

Pastikan template memakai `inventory_hostname`, bukan teks `docker-a` yang
ditulis manual.

#### Ansible kembali menggantung sebelum task berjalan

Pastikan blok `[ssh_connection]` sudah ada di `ansible.cfg` dan hapus socket
sementara:

```bash
rm -f ~/.ansible/cp/*
```

</details>

### Kriteria selesai

- Satu container web berjalan pada setiap EC2.
- Tidak ada container duplikat.
- Port 80 dapat dibuka melalui kedua public IP.
- Isi halaman membedakan `docker-a` dan `docker-b`.
- Health check playbook berhasil pada kedua host.
- Run kedua menghasilkan `failed=0`, `unreachable=0`, dan `changed=0`.
- `requirements.yml` mencatat collection yang diperlukan.
- Tidak ada `docker run` melalui shell pada playbook.

### Pertanyaan refleksi

1. Mengapa template dirender di host, bukan memakai file HTML yang sama persis?
2. Apa keuntungan module Docker dibanding `docker run` melalui shell?
3. Mengapa bind mount dibuat read-only?
4. Apa perbedaan service Docker aktif dan container aplikasi aktif?
5. Mengapa health check memakai `127.0.0.1` dari managed host?
6. Apa fungsi `register`, `until`, `retries`, dan `delay`?
7. Mengapa perubahan template tidak membutuhkan image Docker baru?
8. Mengapa HTTP membutuhkan Docker port mapping dan Security Group rule sekaligus?

Referensi resmi:

- https://docs.ansible.com/ansible/latest/collections/ansible/builtin/file_module.html
- https://docs.ansible.com/ansible/latest/collections/ansible/builtin/template_module.html
- https://docs.ansible.com/ansible/latest/collections/ansible/builtin/uri_module.html
- https://docs.ansible.com/ansible/latest/playbook_guide/playbooks_loops.html#retrying-a-task-until-a-condition-is-met
- https://docs.ansible.com/ansible/latest/collections/community/docker/docker_container_module.html

---

## Checkpoint 8 — buktikan idempotensi

Tanpa mengubah Terraform, inventory, template, variable, atau playbook, jalankan:

```bash
ansible-playbook site.yml
```

### Baca recap

Targetnya:

```text
failed=0
changed=0
```

Jika masih ada `changed`, cari task yang melaporkannya. Jangan langsung memakai
`changed_when: false`; pastikan dahulu task tersebut benar-benar tidak mengubah
host setiap kali dijalankan.

Kemudian ubah satu teks pada template dan jalankan ulang. Hanya perubahan yang
relevan yang seharusnya terjadi, dan halaman baru tetap menghasilkan HTTP 200.

### Kriteria selesai

- Run tanpa perubahan menghasilkan `failed=0`.
- Tidak ada perubahan palsu yang disembunyikan.
- Perubahan template diterapkan pada kedua host.
- Container tidak dibuat ulang tanpa alasan.
- Terraform tetap menunjukkan `No changes` karena perubahan terjadi di dalam
  server, bukan pada infrastrukturnya.

### Pertanyaan refleksi

1. Apa arti idempotent dalam konteks Ansible?
2. Mengapa perubahan template tidak muncul pada `terraform plan`?
3. Apakah idempotent berarti playbook tidak pernah melaporkan `changed`?

---

## Ringkasan untuk wawancara

Jangan menghafal kalimat. Jelaskan dengan bahasamu sendiri:

1. Terraform menyediakan dua EC2, akses jaringan, dan SSH key.
2. Terraform mengeluarkan public IP untuk inventory manual.
3. Ansible terhubung melalui SSH dan mengelola konfigurasi OS.
4. Ansible memastikan Docker aktif dan container berada pada desired state.
5. Run kedua membuktikan bahwa playbook idempotent.

Siapkan pula jawaban konseptual untuk peningkatan production:

- backend EC2 seharusnya private dan berada di belakang load balancer;
- inventory dapat ditemukan secara dinamis dari tag AWS;
- secrets dapat disimpan dengan mekanisme khusus, bukan plaintext;
- Auto Scaling membutuhkan bootstrap atau image strategy yang berbeda;
- public SSH dapat diganti dengan bastion atau Systems Manager.

Tidak perlu mengimplementasikan peningkatan tersebut dalam lab ini.

## Membersihkan lab

Sebelum destroy, pastikan state hanya berisi resource milik lab ini:

```powershell
terraform state list
terraform plan -destroy -out=destroy.tfplan
terraform show destroy.tfplan
```

Periksa bahwa destroy plan tidak menyentuh resource `demo/webapp` atau bucket
state. Jika benar:

```powershell
terraform apply destroy.tfplan
```

Bucket remote state tidak ikut dihapus karena dikelola proyek `bootstrap`.

## Batas waktu

Gunakan timebox agar persiapan wawancara tidak habis untuk troubleshooting:

| Tahap | Batas waktu |
|---|---:|
| Terraform sampai dua EC2 | 2 jam |
| SSH dan inventory | 1 jam |
| Docker dan container | 2 jam |
| Idempotensi dan latihan menjelaskan | 1 jam |

Jika sebuah checkpoint melewati batas waktu, berhenti menambah fitur. Catat
error, pahami penyebabnya, dan prioritaskan kemampuan menjelaskan keputusan yang
sudah dibuat.
