# Webapp Infrastructure Lab

Tujuan playbook ini adalah belajar Terraform dengan menulis konfigurasinya
sendiri. Jangan menyalin solusi lengkap sekaligus. Kerjakan satu checkpoint,
baca hasil `terraform plan`, lalu lanjutkan.

## Aturan belajar

1. Kamu yang menulis file `.tf`.
2. Jalankan `terraform fmt` dan `terraform validate` setelah perubahan kecil.
3. Selalu baca `terraform plan` sebelum `apply`.
4. Jika meminta bantuan AI, minta review atau satu hint, bukan solusi lengkap.
5. Jangan lanjut ke checkpoint berikutnya sebelum checkpoint saat ini berhasil.

## Arsitektur akhir

```text
VPC 10.20.0.0/16
├── Public subnet A  10.20.1.0/24
├── Public subnet B  10.20.2.0/24
├── Private app A    10.20.11.0/24
├── Private app B    10.20.12.0/24
├── Private DB A     10.20.21.0/24
└── Private DB B     10.20.22.0/24
```

Untuk sesi pertama, targetnya hanya membuat VPC. Subnet, route, security group,
ALB, EC2, S3 aplikasi, dan RDS dikerjakan bertahap setelah VPC dipahami.

---

## Checkpoint 0 — pastikan identitas AWS

Buka PowerShell:

```powershell
cd C:\Users\Tecno\Downloads\terraform\demo\webapp
aws sts get-caller-identity
```

Pastikan account yang tampil memang account latihanmu.

### Tugas

Audit `backend.tf` yang sudah tersedia dan cocokkan dengan ketentuan berikut:

| Atribut | Nilai |
|---|---|
| Backend | `s3` |
| Bucket | `terraform-state-420551259386-us-east-1` |
| Key | `demo/web-app/terraform.tfstate` |
| Region | `us-east-1` |
| Encryption | aktif |
| S3 lockfile | aktif |

Jangan menaruh access key atau secret key dalam file tersebut.

Pastikan file itu tidak mengandung access key atau secret key.

---

## Checkpoint 1 — provider AWS

Buat `main.tf`.

### Tugas

1. Tambahkan `required_providers`.
2. Gunakan provider `hashicorp/aws`.
3. Gunakan constraint versi `~> 6.0`.
4. Konfigurasikan provider untuk region `us-east-1`.
5. Belum boleh menambahkan resource.

Jalankan:

```powershell
terraform fmt
terraform init
terraform validate
```

### Kriteria selesai

- Terraform berhasil menginisialisasi backend S3.
- Provider AWS berhasil diunduh.
- `terraform validate` menghasilkan `Success!`.
- Bucket S3 belum menjadi resource di proyek ini; bucket dikelola oleh proyek
  `bootstrap`.

<details>
<summary>Hint checkpoint 1</summary>

Kamu membutuhkan dua blok tingkat atas:

- `terraform { required_providers { ... } }`
- `provider "aws" { ... }`

</details>

---

## Checkpoint 2 — VPC pertama

### Target

Membuat tepat satu VPC:

| Properti | Nilai |
|---|---|
| Terraform address | `aws_vpc.webapp` |
| CIDR | `10.20.0.0/16` |
| DNS support | aktif |
| DNS hostnames | aktif |
| Tag `Name` | `demo-webapp-vpc` |
| Tag `Environment` | `demo` |
| Tag `ManagedBy` | `Terraform` |

### Tugas

Cari dokumentasi resource `aws_vpc`, kemudian tulis resource tersebut sendiri
di `main.tf`.

Referensi:

- https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/vpc

Setelah menulisnya:

```powershell
terraform fmt
terraform validate
terraform plan -out=tfplan
terraform show tfplan
```

### Baca plan

Sebelum apply, pastikan ringkasannya:

```text
Plan: 1 to add, 0 to change, 0 to destroy.
```

Perhatikan nilai yang sudah diketahui dan nilai yang bertuliskan
`known after apply`. Jelaskan kepada diri sendiri mengapa VPC ID belum diketahui.

Jika plan benar:

```powershell
terraform apply tfplan
```

Menggunakan file `tfplan` memastikan Terraform menerapkan plan yang baru saja
kamu periksa.

### Verifikasi

```powershell
terraform state list
terraform state show aws_vpc.webapp
```

Lalu bandingkan dengan AWS:

```powershell
aws ec2 describe-vpcs `
  --filters Name=tag:Name,Values=demo-webapp-vpc `
  --region us-east-1 `
  --query "Vpcs[].{VpcId:VpcId,Cidr:CidrBlock,State:State}" `
  --output table
```

Periksa remote state:

```powershell
aws s3 ls s3://terraform-state-420551259386-us-east-1/demo/web-app/
```

### Kriteria selesai

- `terraform state list` hanya menampilkan `aws_vpc.webapp`.
- VPC berstatus `available`.
- CIDR adalah `10.20.0.0/16`.
- State muncul pada `demo/web-app/terraform.tfstate` di S3.
- Belum ada subnet, Internet Gateway, atau security group buatan kita.

<details>
<summary>Hint checkpoint 2</summary>

Argumen penting pada resource VPC adalah:

- `cidr_block`
- `enable_dns_support`
- `enable_dns_hostnames`
- `tags`

</details>

---

## Pertanyaan refleksi sebelum lanjut

Jawab dengan bahasamu sendiri:

1. Apa perbedaan `10.20.0.0/16` dengan sebuah alamat IP?
2. Mengapa VPC belum bisa menerima trafik internet?
3. Mengapa mengaktifkan DNS tidak otomatis membuat VPC menjadi public?
4. Dari mana Terraform mengetahui ID VPC setelah `apply`?
5. Di mana state proyek ini disimpan?

Jika lima pertanyaan ini sudah jelas, lanjutkan ke subnet.

---

## Checkpoint 3 — dua calon public subnet

Pada tahap ini kita hanya membuat subnet. Walaupun nama dan tag-nya mengandung
kata `public`, keduanya belum benar-benar public karena belum memiliki route
menuju Internet Gateway.

### Target

| Terraform address | CIDR | Availability Zone | Tag `Name` |
|---|---|---|---|
| `aws_subnet.public_a` | `10.20.1.0/24` | AZ tersedia pertama | `demo-webapp-public-a` |
| `aws_subnet.public_b` | `10.20.2.0/24` | AZ tersedia kedua | `demo-webapp-public-b` |

Keduanya harus berada dalam `aws_vpc.webapp`.

### Tugas A — baca Availability Zone

Tambahkan data source `aws_availability_zones` dengan nama lokal `available`.
Batasi hasilnya pada AZ dengan state `available`.

Referensi:

- https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/availability_zones

Data source hanya membaca AWS. Ia tidak membuat Availability Zone.

Setelah ditambahkan:

```powershell
terraform fmt
terraform validate
terraform plan
```

Perhatikan bahwa data source ditandai sebagai proses baca, bukan `+ create`.

<details>
<summary>Hint tugas A</summary>

Alamat data source yang ingin kita hasilkan adalah:

```text
data.aws_availability_zones.available
```

Daftar nama AZ nantinya tersedia melalui atribut `names`.

</details>

### Tugas B — buat dua subnet

Tambahkan dua resource `aws_subnet`. Setiap subnet harus:

1. Mereferensikan `aws_vpc.webapp.id`, bukan menulis VPC ID secara manual.
2. Memakai CIDR sesuai tabel target.
3. Memakai AZ berbeda dari data source:
   - subnet A menggunakan elemen pertama `names`;
   - subnet B menggunakan elemen kedua `names`.
4. Memiliki tag `Name`, `Environment = "demo"`, dan
   `ManagedBy = "Terraform"`.
5. Tidak perlu mengaktifkan `map_public_ip_on_launch`; ALB tidak membutuhkan
   setting tersebut untuk menjadi internet-facing.

Referensi:

- https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/subnet

<details>
<summary>Hint tugas B</summary>

Konsep referensi yang diperlukan:

```text
vpc_id           ← aws_vpc.webapp.id
availability_zone ← data.aws_availability_zones.available.names[index]
```

Gunakan index `0` untuk subnet A dan index `1` untuk subnet B.

</details>

### Plan dan apply

```powershell
terraform fmt
terraform validate
terraform plan -out=tfplan
terraform show tfplan
```

Jika VPC tidak berubah, ringkasan yang diharapkan:

```text
Plan: 2 to add, 0 to change, 0 to destroy.
```

Jika plan benar:

```powershell
terraform apply tfplan
```

### Verifikasi

```powershell
terraform state list
terraform state show aws_subnet.public_a
terraform state show aws_subnet.public_b
```

State seharusnya berisi tepat:

```text
data.aws_availability_zones.available
aws_subnet.public_a
aws_subnet.public_b
aws_vpc.webapp
```

Pastikan:

- Kedua subnet memiliki VPC ID yang sama.
- CIDR kedua subnet tidak overlap.
- Availability Zone keduanya berbeda.
- Route table-nya belum mempunyai route ke Internet Gateway.

### Pertanyaan refleksi subnet

1. Berapa banyak alamat dalam sebuah CIDR `/24`?
2. Mengapa kedua subnet harus memakai AZ berbeda untuk ALB?
3. Apa keuntungan mereferensikan `aws_vpc.webapp.id` daripada menulis
   `vpc-xxxx` secara manual?
4. Mengapa subnet ini belum benar-benar public?

---

## Checkpoint 4 — jadikan kedua subnet public

Pada checkpoint ini kita membuat jalur internet. Tidak ada EC2 atau ALB yang
dibuat, jadi setelah selesai belum ada aplikasi yang dapat dibuka.

### Resource target

| Terraform address | Fungsi |
|---|---|
| `aws_internet_gateway.webapp` | Gateway internet untuk VPC |
| `aws_route_table.public` | Route table milik public subnets |
| `aws_route.public_internet` | Default IPv4 route menuju gateway |
| `aws_route_table_association.public_a` | Memasang route table ke subnet A |
| `aws_route_table_association.public_b` | Memasang route table ke subnet B |

Plan akhir checkpoint ini seharusnya menambah lima resource.

### Tugas A — Internet Gateway

Buat sebuah `aws_internet_gateway` dan pasangkan ke
`aws_vpc.webapp.id`.

Tambahkan tag:

```text
Name        = demo-webapp-igw
Environment = demo
ManagedBy   = Terraform
```

Referensi:

- https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/internet_gateway

<details>
<summary>Hint tugas A</summary>

Resource harus memiliki alamat:

```text
aws_internet_gateway.webapp
```

Argumen yang menghubungkannya ke VPC adalah `vpc_id`.

</details>

Setelah menulis:

```powershell
terraform fmt
terraform validate
terraform plan
```

Pada tahap ini plan hanya boleh menambahkan satu Internet Gateway. Membuat
gateway belum membuat subnet public karena route table belum menunjuk kepadanya.

### Tugas B — public route table

Buat `aws_route_table.public` di dalam VPC yang sama. Beri tag:

```text
Name        = demo-webapp-public
Environment = demo
ManagedBy   = Terraform
```

Jangan menulis default route sebagai inline `route` block. Pada latihan ini,
buat route sebagai resource terpisah agar lifecycle route dapat diamati.

Referensi:

- https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/route_table

### Tugas C — default route

Buat `aws_route.public_internet` dengan:

| Atribut | Nilai konseptual |
|---|---|
| Route table | ID dari `aws_route_table.public` |
| Destination IPv4 | `0.0.0.0/0` |
| Target | ID dari `aws_internet_gateway.webapp` |

Referensi:

- https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/route

<details>
<summary>Hint tugas C</summary>

Tiga argumen pentingnya adalah:

```text
route_table_id
destination_cidr_block
gateway_id
```

Semua ID harus berasal dari referensi resource, bukan ID yang ditulis manual.

</details>

### Tugas D — association

Route table tidak berlaku pada subnet hanya karena berada dalam VPC yang sama.
Buat dua `aws_route_table_association`:

```text
aws_route_table_association.public_a
aws_route_table_association.public_b
```

Masing-masing membutuhkan:

- ID subnet yang sesuai.
- ID `aws_route_table.public`.

Referensi:

- https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/route_table_association

### Plan dan apply

```powershell
terraform fmt
terraform validate
terraform plan -out=tfplan
terraform show tfplan
```

Jika resource checkpoint sebelumnya tidak berubah, ringkasan yang diharapkan:

```text
Plan: 5 to add, 0 to change, 0 to destroy.
```

Periksa bahwa tidak ada VPC atau subnet yang akan diganti. Jika benar:

```powershell
terraform apply tfplan
```

### Verifikasi melalui Terraform

```powershell
terraform state list
terraform state show aws_internet_gateway.webapp
terraform state show aws_route_table.public
terraform state show aws_route.public_internet
terraform state show aws_route_table_association.public_a
terraform state show aws_route_table_association.public_b
```

### Verifikasi melalui AWS CLI

Ambil VPC ID:

```powershell
$vpcId = aws ec2 describe-vpcs `
  --filters "Name=tag:Name,Values=demo-webapp-vpc" `
  --query "Vpcs[0].VpcId" `
  --output text
```

Periksa Internet Gateway:

```powershell
aws ec2 describe-internet-gateways `
  --filters "Name=attachment.vpc-id,Values=$vpcId" `
  --query "InternetGateways[].{Id:InternetGatewayId,Attachments:Attachments}" `
  --output json
```

Periksa public route table:

```powershell
aws ec2 describe-route-tables `
  --filters `
    "Name=vpc-id,Values=$vpcId" `
    "Name=tag:Name,Values=demo-webapp-public" `
  --query "RouteTables[].{Id:RouteTableId,Routes:Routes,Associations:Associations}" `
  --output json
```

Cari bukti berikut:

```text
DestinationCidrBlock = 0.0.0.0/0
GatewayId            = igw-...
State                = active
```

Pastikan route table memiliki dua association dengan subnet A dan subnet B.

### Pertanyaan refleksi routing

1. Mengapa Internet Gateway dipasang ke VPC, bukan dibuat satu per subnet?
2. Apa fungsi route-table association?
3. Mengapa route `0.0.0.0/0` tidak menggantikan route `10.20.0.0/16 local`?
4. Apakah membuat route ini otomatis memberi EC2 sebuah public IP?
5. Apa perbedaan route table dengan security group?

---

## Checkpoint 5 — private app subnets

EC2 aplikasi tidak akan ditempatkan bersama ALB di public subnets. Kita membuat
dua subnet private pada AZ yang sama dengan pasangan public subnet sebelumnya.

```text
AZ pertama:
├── public_a  10.20.1.0/24   → ALB
└── app_a     10.20.11.0/24  → EC2

AZ kedua:
├── public_b  10.20.2.0/24   → ALB
└── app_b     10.20.12.0/24  → EC2
```

### Prasyarat

Rapikan konfigurasi lama terlebih dahulu:

```powershell
terraform fmt
terraform fmt -check
terraform validate
```

Jangan lanjut jika `terraform fmt -check` masih mengembalikan exit code selain
`0`.

### Resource target

| Terraform address | Fungsi |
|---|---|
| `aws_subnet.app_a` | Private app subnet pada AZ pertama |
| `aws_subnet.app_b` | Private app subnet pada AZ kedua |
| `aws_route_table.app_private` | Route table khusus app subnets |
| `aws_route_table_association.app_a` | Memasang route table ke app subnet A |
| `aws_route_table_association.app_b` | Memasang route table ke app subnet B |

### Tugas A — dua app subnets

Buat dua `aws_subnet` berikut:

| Address | CIDR | AZ | Tag `Name` |
|---|---|---|---|
| `aws_subnet.app_a` | `10.20.11.0/24` | `names[0]` | `demo-webapp-app-a` |
| `aws_subnet.app_b` | `10.20.12.0/24` | `names[1]` | `demo-webapp-app-b` |

Ketentuan:

1. Gunakan `aws_vpc.webapp.id`.
2. Gunakan data source Availability Zone yang sudah ada.
3. Set `map_public_ip_on_launch = false` secara eksplisit.
4. Tambahkan `Environment = "demo"` dan `ManagedBy = "Terraform"`.

<details>
<summary>Hint tugas A</summary>

Strukturnya mirip dengan public subnet. Yang berubah adalah CIDR, tag `Name`,
dan nilai `map_public_ip_on_launch`.

</details>

Setelah menulis:

```powershell
terraform fmt
terraform validate
terraform plan
```

Plan sementara seharusnya menambahkan dua subnet tanpa mengganti resource lama.

### Tugas B — private route table

Buat `aws_route_table.app_private` di `aws_vpc.webapp` dengan tag:

```text
Name        = demo-webapp-app-private
Environment = demo
ManagedBy   = Terraform
```

Jangan tambahkan route `0.0.0.0/0`. AWS otomatis memberi route lokal untuk CIDR
VPC. Karena tidak ada default route ke IGW atau NAT, subnet ini belum memiliki
jalur keluar ke internet.

### Tugas C — association

Buat:

```text
aws_route_table_association.app_a
aws_route_table_association.app_b
```

Pasangkan setiap app subnet ke `aws_route_table.app_private`.

### Plan dan apply

```powershell
terraform fmt
terraform fmt -check
terraform validate
terraform plan -out=tfplan
terraform show tfplan
```

Jika resource lama tidak berubah, ringkasan yang diharapkan:

```text
Plan: 5 to add, 0 to change, 0 to destroy.
```

Pastikan tidak ada VPC, public subnet, route, atau Internet Gateway yang
diganti. Jika benar:

```powershell
terraform apply tfplan
```

### Verifikasi Terraform

```powershell
terraform state list
terraform state show aws_subnet.app_a
terraform state show aws_subnet.app_b
terraform state show aws_route_table.app_private
```

Periksa:

- `app_a` dan `public_a` berada di AZ yang sama.
- `app_b` dan `public_b` berada di AZ yang sama.
- App subnets tidak otomatis memberikan public IP.
- App route table hanya mempunyai route `10.20.0.0/16 → local`.

### Verifikasi AWS CLI

```powershell
$vpcId = aws ec2 describe-vpcs `
  --filters "Name=tag:Name,Values=demo-webapp-vpc" `
  --query "Vpcs[0].VpcId" `
  --output text

aws ec2 describe-route-tables `
  --filters `
    "Name=vpc-id,Values=$vpcId" `
    "Name=tag:Name,Values=demo-webapp-app-private" `
  --query "RouteTables[].{Id:RouteTableId,Routes:Routes,Associations:Associations}" `
  --output json
```

Hasilnya tidak boleh memiliki:

```text
0.0.0.0/0 → igw-...
0.0.0.0/0 → nat-...
```

### Pertanyaan refleksi private subnet

1. Mengapa `map_public_ip_on_launch = false` saja belum cukup untuk
   mendefinisikan sebuah private subnet?
2. Bagaimana ALB di public subnet tetap dapat mencapai EC2 di app subnet?
3. Bisakah EC2 di app subnet mengunduh package dari internet saat ini?
4. Mengapa app subnet A dipasangkan dengan AZ public subnet A?
5. Apa yang harus ditambahkan jika EC2 private membutuhkan akses outbound ke
   internet tanpa menerima koneksi inbound dari internet?

---

## Checkpoint 6 — security group ALB dan aplikasi

Checkpoint ini membuat firewall untuk dua lapisan aplikasi, tetapi belum
membuat ALB atau EC2.

Target alirannya:

```text
Internet --HTTP:80--> ALB SG --HTTP:80--> App SG
```

Security group dipasang pada network interface milik resource, bukan pada
subnet. Karena itu kedua security group harus mereferensikan VPC dengan
`aws_vpc.webapp.id`.

### Konsep sebelum menulis

Security group bersifat stateful. Jika request masuk diizinkan, traffic balasan
untuk koneksi tersebut otomatis diizinkan. Rule balasan terpisah tidak perlu
dibuat.

Gunakan resource rule terpisah, bukan blok `ingress` dan `egress` inline:

- `aws_vpc_security_group_ingress_rule`
- `aws_vpc_security_group_egress_rule`

Pemisahan ini membuat hubungan ALB SG dan App SG lebih jelas serta menghindari
dependency melingkar di dalam dua resource security group.

### Resource target

Buat lima resource berikut di `main.tf`:

1. `aws_security_group.alb`
2. `aws_security_group.app`
3. `aws_vpc_security_group_ingress_rule.alb_http`
4. `aws_vpc_security_group_egress_rule.alb_to_app`
5. `aws_vpc_security_group_ingress_rule.app_from_alb`

Jangan membuat rule SSH dan jangan menggunakan default security group VPC.

### Tugas A — dua security group

Buat security group `alb` dan `app`. Masing-masing memerlukan:

- `name`
- `description`
- `vpc_id = aws_vpc.webapp.id`
- tag `Name`, `Environment`, dan `ManagedBy`

Gunakan nama AWS yang berbeda, misalnya `demo-webapp-alb` dan
`demo-webapp-app`.

Belum perlu menulis blok `ingress` atau `egress` di dalam kedua resource ini.

### Tugas B — internet menuju ALB

Buat ingress rule `alb_http` dengan spesifikasi:

| Attribute | Nilai |
|---|---|
| `security_group_id` | ID security group ALB |
| `cidr_ipv4` | `0.0.0.0/0` |
| `ip_protocol` | `tcp` |
| `from_port` | `80` |
| `to_port` | `80` |
| `description` | Jelaskan bahwa rule menerima HTTP publik |

Rule ini adalah satu-satunya pintu masuk publik pada checkpoint ini.

### Tugas C — ALB menuju aplikasi

Buat egress rule `alb_to_app` pada security group ALB:

| Attribute | Nilai |
|---|---|
| `security_group_id` | ID security group ALB |
| `referenced_security_group_id` | ID security group App |
| `ip_protocol` | `tcp` |
| `from_port` | `80` |
| `to_port` | `80` |

Perhatikan bahwa destination-nya adalah security group App, bukan CIDR private
subnet dan bukan `0.0.0.0/0`.

### Tugas D — aplikasi menerima hanya dari ALB

Buat ingress rule `app_from_alb` pada security group App:

| Attribute | Nilai |
|---|---|
| `security_group_id` | ID security group App |
| `referenced_security_group_id` | ID security group ALB |
| `ip_protocol` | `tcp` |
| `from_port` | `80` |
| `to_port` | `80` |

Jangan memberikan App SG ingress dari `0.0.0.0/0`. Referensi security group
berarti hanya network interface yang memakai ALB SG yang boleh memulai koneksi
HTTP menuju aplikasi.

App SG belum diberi egress untuk memulai koneksi baru. Respons HTTP tetap bisa
keluar karena security group bersifat stateful. Kebutuhan outbound aplikasi
akan ditentukan saat membahas EC2, NAT, dan VPC Endpoint.

### Format, validasi, dan plan

Jalankan:

```powershell
terraform fmt
terraform validate
terraform plan -out=tfplan
terraform show tfplan
```

Target plan:

```text
Plan: 5 to add, 0 to change, 0 to destroy.
```

Jangan apply jika Terraform ingin mengganti atau menghancurkan resource
networking yang sudah ada.

Jika plan sesuai:

```powershell
terraform apply tfplan
terraform plan
```

Plan terakhir harus menunjukkan `No changes`.

### Verifikasi

Cari ID kedua security group dari state:

```powershell
terraform state show aws_security_group.alb
terraform state show aws_security_group.app
```

Kemudian lihat rule melalui AWS CLI. Isi `$vpcId` dari atribut `id` pada output
`terraform state show aws_vpc.webapp`:

```powershell
$vpcId = "vpc-xxxxxxxxxxxxxxxxx"

aws ec2 describe-security-groups `
  --region us-east-1 `
  --filters "Name=vpc-id,Values=$vpcId" `
  --query "SecurityGroups[?starts_with(GroupName, 'demo-webapp')].{Name:GroupName,Ingress:IpPermissions,Egress:IpPermissionsEgress}" `
  --output json
```

### Pertanyaan refleksi security group

Tuliskan jawaban di `ANSWER.md`:

1. Mengapa App SG mereferensikan ALB SG, bukan CIDR public subnet?
2. Mengapa App SG tidak boleh menerima HTTP langsung dari `0.0.0.0/0`?
3. Mengapa respons HTTP dari aplikasi tidak membutuhkan egress rule khusus?
4. Apakah rule Security Group dapat membuat subnet private memiliki akses
   internet? Jelaskan hubungan Security Group dan route table.
5. Jika nanti port aplikasi berubah menjadi `8080`, rule mana saja yang harus
   berubah dan port mana yang tetap `80`?

---

## Checkpoint 7 — dua web server EC2 private

Checkpoint ini membuat satu EC2 di setiap app subnet. Keduanya tidak memiliki
public IP, SSH key, atau akses internet. Aplikasi demo memakai Python yang sudah
tersedia di Amazon Linux 2023 sehingga proses boot tidak perlu mengunduh
package. Amazon Linux 2023 menyediakan system Python pada `/usr/bin/python3`.

Target:

```text
app subnet A                    app subnet B
┌──────────────────┐           ┌──────────────────┐
│ EC2 app_a        │           │ EC2 app_b        │
│ private IP only  │           │ private IP only  │
│ App SG           │           │ App SG           │
│ HTTP :80         │           │ HTTP :80         │
└──────────────────┘           └──────────────────┘
```

ALB belum dibuat pada checkpoint ini, jadi web server belum dapat dibuka dari
browser. Kita akan membuktikan kesehatannya melalui target group pada checkpoint
berikutnya.

### Prasyarat — selesaikan perubahan Checkpoint 6

Perubahan nama `demo-app-alb` menjadi `demo-webapp-app` mengganti App SG karena
nama Security Group immutable. Sebelum menulis EC2, jalankan:

```powershell
terraform plan -out=tfplan
terraform show tfplan
terraform apply tfplan
terraform plan
```

Replacement aman pada tahap ini karena App SG belum dipasang pada EC2. Pastikan
plan terakhir menunjukkan `No changes`.

### Resource target

Tambahkan tiga blok ke `main.tf`:

1. `data.aws_ami.amazon_linux`
2. `aws_instance.app_a`
3. `aws_instance.app_b`

Data source AMI hanya membaca katalog AWS dan tidak dihitung sebagai resource
yang dibuat. Target plan checkpoint ini adalah dua EC2 baru.

### Tugas A — cari AMI secara dinamis

Jangan menyalin AMI ID dari tutorial karena ID berbeda per region dan dapat
berubah ketika image baru dirilis.

Buat `data "aws_ami" "amazon_linux"` dengan:

- `most_recent = true`
- `owners = ["amazon"]`
- filter `name` bernilai `al2023-ami-2023.*-x86_64`
- filter `architecture` bernilai `x86_64`
- filter `root-device-type` bernilai `ebs`
- filter `virtualization-type` bernilai `hvm`

Setiap filter ditulis sebagai blok `filter` yang mempunyai atribut `name` dan
`values`.

Setelah menulis data source, buktikan AMI yang dipilih:

```powershell
terraform console
```

Di dalam console:

```hcl
data.aws_ami.amazon_linux.id
data.aws_ami.amazon_linux.name
```

Keluar dengan `exit`.

### Tugas B — buat bootstrap script lokal

Buat file `user_data.sh` di folder yang sama dengan `main.tf`. Script harus:

1. memakai shebang Bash;
2. membuat folder `/opt/webapp`;
3. membuat `/opt/webapp/index.html` yang menampilkan hostname instance;
4. membuat systemd service bernama `webapp.service`;
5. menjalankan `/usr/bin/python3 -m http.server 80 --directory /opt/webapp`;
6. menjalankan `systemctl daemon-reload`;
7. mengaktifkan dan memulai service tersebut.

Gunakan heredoc shell untuk menulis file HTML dan unit systemd. Jangan memakai
`dnf install`, `yum`, `curl`, atau download eksternal karena instance belum
memiliki NAT Gateway.

### Tugas C — EC2 app A

Buat `aws_instance.app_a` dengan:

| Attribute | Nilai |
|---|---|
| `ami` | ID dari data source Amazon Linux |
| `instance_type` | `t3.micro` |
| `subnet_id` | ID app subnet A |
| `vpc_security_group_ids` | list berisi ID App SG |
| `associate_public_ip_address` | `false` |
| `key_name` | jangan ditulis |
| `user_data` | isi file `user_data.sh` melalui fungsi `file()` |
| `user_data_replace_on_change` | `true` |

Gunakan `${path.module}` agar lokasi script tidak bergantung pada current
working directory.

Tambahkan `metadata_options` yang mengaktifkan metadata endpoint dan mewajibkan
token IMDSv2:

```text
http_endpoint = enabled
http_tokens   = required
```

Tambahkan tag:

```text
Name        = demo-webapp-app-a
Environment = demo
ManagedBy   = Terraform
```

### Tugas D — EC2 app B

Buat resource kedua dengan konfigurasi yang sama, tetapi:

- alamat Terraform-nya `aws_instance.app_b`;
- menggunakan app subnet B;
- tag Name adalah `demo-webapp-app-b`.

Kita sengaja menulis dua resource eksplisit terlebih dahulu. Refactoring ke
`for_each` dapat dilakukan setelah alur dasarnya dipahami.

### Penyimpanan root

Pada masing-masing EC2, tambahkan blok `root_block_device`:

```text
encrypted   = true
volume_type = gp3
volume_size = 8
```

Ini membuat dua volume EBS terenkripsi berukuran 8 GiB. Volume tersebut akan
ikut dihapus ketika instance dihancurkan oleh Terraform.

### Format, validasi, dan plan

Jalankan:

```powershell
terraform fmt
terraform validate
terraform plan -out=tfplan
terraform show tfplan
```

Target setelah prasyarat Checkpoint 6 sudah di-apply:

```text
Plan: 2 to add, 0 to change, 0 to destroy.
```

Periksa khususnya:

- kedua instance berada di app subnet yang berbeda;
- `associate_public_ip_address = false`;
- keduanya memakai App SG;
- tidak ada `key_name`;
- tidak ada NAT Gateway atau Elastic IP yang ikut dibuat.

`t3.micro` saat checkpoint ini dibuat ditandai AWS sebagai Free Tier eligible di
`us-east-1`. Status eligible tidak menjamin tagihan nol apabila kuota atau kredit
akun telah habis. Dua instance juga memakai jam pemakaian secara bersamaan.

Jika plan sesuai, apply saved plan tersebut dan verifikasi kembali:

```powershell
terraform apply tfplan
terraform plan
```

### Verifikasi

Lihat state masing-masing instance:

```powershell
terraform state show aws_instance.app_a
terraform state show aws_instance.app_b
```

Verifikasi melalui AWS CLI:

```powershell
aws ec2 describe-instances `
  --region us-east-1 `
  --filters "Name=tag:Name,Values=demo-webapp-app-*" `
  --query "Reservations[].Instances[].{Name:Tags[?Key=='Name']|[0].Value,Id:InstanceId,State:State.Name,AZ:Placement.AvailabilityZone,PrivateIP:PrivateIpAddress,PublicIP:PublicIpAddress,Subnet:SubnetId}" `
  --output table
```

Kriteria berhasil:

- keduanya berstatus `running`;
- AZ dan subnet-nya berbeda;
- masing-masing memiliki private IP;
- kolom public IP kosong.

### Pertanyaan refleksi EC2 private

Tuliskan jawaban di `ANSWER.md`:

1. Mengapa AMI dicari dengan data source daripada memakai AMI ID tutorial?
2. Mengapa EC2 dapat menjalankan `user_data.sh` walaupun tidak memiliki NAT?
3. Mengapa kita tidak mengisi `key_name`?
4. Apakah `associate_public_ip_address = false` sendirian cukup menjadikan EC2
   private?
5. Apa akibat `user_data_replace_on_change = true` ketika isi script berubah?
6. Mengapa belum bisa menguji halaman web langsung dari laptop?

---

## Checkpoint 8 — Application Load Balancer

Checkpoint ini membuka satu-satunya pintu publik menuju aplikasi. ALB menerima
HTTP dari internet dan membuat koneksi baru menuju salah satu EC2 private yang
sehat.

Target akhir:

```text
Internet
   |
   v
ALB listener :80                   public subnet A + B
   |
   v
Target group :80
   |-----------------------|
   v                       v
EC2 app A :80          EC2 app B :80
private subnet A       private subnet B
```

ALB dikenai biaya selama aktif, ditambah biaya kapasitas/data yang digunakan.
Selesaikan pengujian checkpoint ini lalu destroy lab jika tidak akan langsung
melanjutkan.

### Prasyarat

Pastikan checkpoint EC2 stabil:

```powershell
terraform plan
```

Hasilnya harus `No changes`. Kedua EC2 juga harus berstatus `running` dan status
check `ok`.

### Resource target

Buat lima resource:

1. `aws_lb_target_group.webapp`
2. `aws_lb_target_group_attachment.app_a`
3. `aws_lb_target_group_attachment.app_b`
4. `aws_lb.webapp`
5. `aws_lb_listener.http`

Tambahkan satu output `alb_dns_name`. Output bukan resource AWS sehingga tidak
menambah jumlah pada ringkasan plan.

### Tugas A — target group

Target group adalah daftar backend yang dapat menerima request dari ALB. Buat
`aws_lb_target_group.webapp` dengan:

| Attribute | Nilai |
|---|---|
| `name` | `demo-webapp-tg` |
| `port` | `80` |
| `protocol` | `HTTP` |
| `target_type` | `instance` |
| `vpc_id` | ID VPC webapp |
| `deregistration_delay` | `30` |

Tambahkan blok `health_check`:

| Attribute | Nilai |
|---|---|
| `enabled` | `true` |
| `path` | `/` |
| `protocol` | `HTTP` |
| `port` | `traffic-port` |
| `matcher` | `200` |
| `interval` | `30` |
| `timeout` | `5` |
| `healthy_threshold` | `2` |
| `unhealthy_threshold` | `2` |

Gunakan tag `Name`, `Environment`, dan `ManagedBy` seperti resource lain.

Health check tidak sekadar memastikan EC2 berstatus `running`. Ia membuktikan
bahwa web server benar-benar menjawab HTTP `200` pada path `/`.

### Tugas B — daftarkan dua EC2

Buat dua `aws_lb_target_group_attachment`. Keduanya memakai ARN target group dan
port `80`, tetapi target ID-nya berbeda:

- attachment `app_a` menggunakan ID `aws_instance.app_a`;
- attachment `app_b` menggunakan ID `aws_instance.app_b`.

`target_id` membutuhkan ID instance berupa string, bukan seluruh object
resource.

### Tugas C — internet-facing ALB

Buat `aws_lb.webapp` dengan:

| Attribute | Nilai |
|---|---|
| `name` | `demo-webapp-alb` |
| `internal` | `false` |
| `load_balancer_type` | `application` |
| `security_groups` | list berisi ID ALB SG |
| `subnets` | list berisi ID public subnet A dan B |
| `enable_deletion_protection` | `false` |

Tambahkan tag `Name`, `Environment`, dan `ManagedBy`.

Jangan memasukkan app subnet ke atribut `subnets`. ALB harus berada di dua
public subnet agar node ALB tersedia pada dua Availability Zone dan dapat
menggunakan route menuju Internet Gateway.

`internal = false` berarti internet-facing. AWS akan menyediakan DNS publik dan
alamat publik untuk node ALB; kita tidak membuat Elastic IP sendiri.

### Tugas D — listener HTTP

Listener adalah bagian ALB yang menunggu koneksi client. Buat
`aws_lb_listener.http` dengan:

| Attribute | Nilai |
|---|---|
| `load_balancer_arn` | ARN ALB webapp |
| `port` | `80` |
| `protocol` | `HTTP` |

Tambahkan satu blok `default_action`:

```text
type             = forward
target_group_arn = ARN target group webapp
```

ALB SG sudah menerima TCP port 80 dari `0.0.0.0/0` dan hanya boleh mengirim TCP
port 80 menuju App SG. App SG hanya menerima port 80 dari ALB SG. Tidak perlu
membuat Security Group baru.

### Tugas E — output DNS

Buat file `outputs.tf` agar output tidak bercampur dengan resource utama. Isinya
adalah output bernama `alb_dns_name` yang mengambil atribut `dns_name` dari ALB.

Opsional: tambahkan output `webapp_url` dengan nilai yang menggabungkan awalan
`http://` dan DNS ALB.

Jangan hardcode DNS karena nilainya baru diketahui setelah apply.

### Format, validasi, dan plan

Jalankan:

```powershell
terraform fmt
terraform validate
terraform plan -out=tfplan
terraform show tfplan
```

Target plan:

```text
Plan: 5 to add, 0 to change, 0 to destroy.
```

Periksa bahwa:

- ALB memakai public subnet A dan B;
- ALB memakai ALB SG, bukan App SG;
- target group berada pada VPC webapp;
- attachment menunjuk dua EC2 yang berbeda;
- listener meneruskan request ke target group;
- tidak ada NAT Gateway, Elastic IP, atau public IP EC2 yang ikut dibuat.

Jika plan sesuai:

```powershell
terraform apply tfplan
terraform plan
```

Pembuatan ALB dapat membutuhkan beberapa menit. Tunggu sampai apply selesai dan
plan terakhir menunjukkan `No changes`.

### Verifikasi target health

Ambil ARN target group berdasarkan nama:

```powershell
$tgArn = aws elbv2 describe-target-groups `
  --region us-east-1 `
  --names demo-webapp-tg `
  --query "TargetGroups[0].TargetGroupArn" `
  --output text

aws elbv2 describe-target-health `
  --region us-east-1 `
  --target-group-arn $tgArn `
  --query "TargetHealthDescriptions[].{Target:Target.Id,Port:Target.Port,State:TargetHealth.State,Reason:TargetHealth.Reason}" `
  --output table
```

Kedua target mungkin berstatus `initial` selama health check awal. Tunggu sekitar
satu menit dan ulangi sampai keduanya `healthy`. Jika tetap `unhealthy`, jangan
membuka rule App ke `0.0.0.0/0`; periksa service, port, health-check path, dan
relasi ALB SG menuju App SG.

### Buka aplikasi

Ambil DNS dan buka melalui HTTP:

```powershell
$albDns = terraform output -raw alb_dns_name
$url = "http://$albDns"
$url
Invoke-WebRequest -Uri $url -UseBasicParsing | Select-Object -ExpandProperty Content
```

DNS atau ALB dapat memerlukan waktu singkat sebelum siap. Refresh beberapa kali
untuk melihat hostname backend yang merespons:

```powershell
1..10 | ForEach-Object {
  (Invoke-WebRequest -Uri $url -UseBasicParsing).Content
  Start-Sleep -Seconds 1
}
```

ALB tidak menjamin pola round-robin sederhana pada setiap request, tetapi dalam
beberapa percobaan kedua hostname biasanya akan terlihat.

### Pertanyaan refleksi ALB

Tuliskan jawaban di `ANSWER.md`:

1. Mengapa ALB ditempatkan di public subnet sedangkan EC2 tetap di private
   subnet?
2. Apa perbedaan listener dengan target group?
3. Mengapa internet-facing ALB membutuhkan dua public subnet di Availability
   Zone berbeda?
4. Apa yang terjadi jika salah satu EC2 gagal health check?
5. Apakah keberadaan ALB membuat EC2 memiliki public IP atau menjadi public?
6. Mengapa NAT Gateway tidak diperlukan agar laptop dapat menerima halaman dari
   EC2 melalui ALB?

---

## Checkpoint berikutnya — masih dikunci

Setelah ALB berhasil, tahap berikutnya akan menambahkan lapisan data secara
bertahap: S3 melalui VPC Endpoint, lalu private database subnet dan RDS. Route 53
akan dikerjakan terakhir karena memerlukan domain yang dimiliki pengguna.

---

## Membersihkan lab

Jangan destroy sebelum checkpoint selesai dan state telah diverifikasi.

Ketika memang ingin menghapus VPC lab:

```powershell
terraform plan -destroy -out=destroy.tfplan
terraform show destroy.tfplan
terraform apply destroy.tfplan
```

Perintah tersebut tidak menghapus bucket state karena bucket dikelola oleh
proyek `bootstrap`, bukan proyek `demo/webapp`.
