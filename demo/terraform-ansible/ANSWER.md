# Jawaban Refleksi

Tuliskan jawaban checkpoint dengan bahasamu sendiri. Jangan menyalin definisi
dokumentasi tanpa menjelaskan hubungannya dengan lab.

### Pertanyaan refleksi

1. Mengapa private key tidak boleh diberikan kepada Terraform?

Private key adalah kredensial rahasia yang membuktikan identitas kita ketika
melakukan SSH. Terraform hanya membutuhkan public key untuk dipasang pada EC2,
sedangkan private key cukup disimpan pada mesin yang menjalankan Ansible. Jika
private key dimasukkan sebagai nilai resource Terraform, key tersebut dapat
tersimpan di state yang mungkin dapat dibaca oleh anggota tim lain.

2. Mengapa Ansible tidak dijalankan langsung dari PowerShell biasa?

Windows bukan control node yang didukung Ansible secara native. PowerShell dan
Git Bash hanya menyediakan shell, tetapi tidak mengubah Windows menjadi
environment POSIX/Linux yang dibutuhkan Ansible. Karena itu, pada lab ini
Ansible dijalankan dari Ubuntu melalui WSL.

3. Apa konsekuensinya jika default VPC account sudah dihapus?

Data source yang mencari default VPC akan gagal sehingga Terraform tidak dapat
melanjutkan plan. Jika tetap ingin menjalankan lab, kita harus membuat network
sendiri, bukan hanya subnet: VPC, subnet, Internet Gateway, route table, route
menuju internet, route-table association, dan Security Group. Karena itu akan
memperbesar scope, playbook meminta kita berhenti jika default VPC tidak ada.


1. Apa perbedaan data source dan resource?

Data source hanya membaca informasi dari objek yang sudah tersedia dan tidak
mengelola lifecycle objek tersebut. Resource mendeklarasikan desired state dan
Terraform dapat membuat, memperbarui, mengganti, atau menghancurkannya agar
kondisi nyata sesuai dengan konfigurasi.

2. Mengapa AMI dicari secara dinamis?

AMI ID dapat berbeda antar-region dan image baru diterbitkan secara berkala.
Pencarian dinamis dengan filter membuat konfigurasi tetap dapat memilih Ubuntu
yang sesuai tanpa bergantung pada satu AMI ID yang bisa menjadi usang.

3. Apa risiko memakai hasil pertama tanpa filter yang cukup spesifik?

Terraform dapat memilih image yang salah, misalnya OS, architecture, tipe root
device, atau publisher yang tidak sesuai. Akibatnya EC2 dapat gagal berjalan,
tidak kompatibel dengan playbook Ansible, atau memakai image yang tidak
dipercaya. Karena itu owner dan atribut teknis AMI harus dibatasi dengan filter.



1. Mengapa kedua server dapat memakai Security Group yang sama?

Security Group bersifat reusable dalam satu VPC dan dapat dipasang pada beberapa
network interface. Karena kedua EC2 membutuhkan kebijakan akses yang sama,
keduanya dapat memakai Security Group yang sama tanpa menduplikasi rule.

2. Apakah public IP otomatis membuat semua port EC2 terbuka?

Tidak. Public IP hanya membuat alamat instance dapat dirutekan dari internet.
Koneksi masuk tetap harus diizinkan secara eksplisit oleh ingress rule Security
Group dan didukung oleh route jaringan yang sesuai.

3. Mengapa instalasi package dan image pull membutuhkan egress?

Server harus memulai koneksi keluar menuju package repository dan container
registry. Karena itu Security Group membutuhkan egress, dan subnet juga harus
memiliki route yang dapat membawa trafik tersebut menuju internet.

4. Mengapa Terraform hanya mengirim public key ke AWS?

Public key memungkinkan EC2 memverifikasi bahwa client mempunyai private key
pasangannya tanpa private key tersebut dikirim melalui jaringan. Private key
tetap berada pada komputer operator dan dipakai oleh SSH atau Ansible untuk
membuktikan identitas.

5. Apa hubungan Security Group egress dengan route table subnet?

Route table menentukan jalur yang dapat dilalui paket, sedangkan Security Group
menentukan apakah trafik tersebut diizinkan. Egress `0.0.0.0/0` tidak otomatis
memberikan akses internet jika subnet tidak mempunyai route menuju Internet
Gateway atau jalur internet lainnya.

6. Mengapa `0.0.0.0/0` diterima untuk HTTP demo tetapi ditolak untuk SSH?

HTTP adalah layanan yang memang ingin dibuka kepada publik dalam demo ini.
Sebaliknya, SSH memberikan akses administratif ke server sehingga sumbernya
dibatasi hanya ke public IPv4 operator dengan prefix `/32` untuk mengurangi
permukaan serangan.

### Checkpoint 4 — dua EC2 dengan `for_each`

1. Mengapa `for_each` lebih sesuai daripada dua resource block identik?

`for_each` menghindari duplikasi konfigurasi dan memberikan identitas yang
stabil berdasarkan key, yaitu `docker-a` dan `docker-b`. Perubahan konfigurasi
bersama cukup dilakukan pada satu resource block dan berlaku pada kedua EC2.

2. Mengapa server sengaja belum memakai `user_data`?

Lab ini memisahkan tanggung jawab alat. Terraform menyediakan lifecycle
infrastruktur, sedangkan Ansible mengelola konfigurasi OS, instalasi Docker, dan
deployment aplikasi secara idempotent. Memasang Docker melalui `user_data` akan
mengaburkan pemisahan tersebut.

3. Apa yang terjadi pada address resource jika sebuah nama dihapus dari
   collection `for_each`?

Terraform akan merencanakan destroy hanya untuk resource instance dengan key
yang dihapus. Misalnya, menghapus `docker-b` tidak mengubah address
`docker-a`, sehingga instance `docker-a` tetap mempunyai identitas state yang
sama.

4. Mengapa subnet IDs diurutkan sebelum index `0` dipilih?

Data source subnet menghasilkan collection yang urutannya tidak boleh dianggap
stabil. Mengurutkan IDs lebih dahulu membuat pilihan index `0` deterministik dan
mengurangi risiko Terraform memilih subnet berbeda tanpa perubahan intent.

5. Mengapa `vpc_security_group_ids` berbentuk list sedangkan `subnet_id` hanya
   satu string?

Satu network interface EC2 dapat memakai beberapa Security Group sekaligus,
sehingga atributnya menerima list ID. Sebaliknya, satu network interface hanya
ditempatkan pada satu subnet, sehingga `subnet_id` menerima satu ID.

6. Apa perbedaan EC2 berstatus `running` dengan instance status check `ok`?

`running` berarti hypervisor AWS sudah menyalakan instance. Status check `ok`
menunjukkan pemeriksaan sistem AWS dan instance telah lulus, sehingga OS serta
networking dasar lebih mungkin siap digunakan.

7. Mengapa perubahan tag Name dapat berbeda per instance walaupun hanya ada satu
   resource block?

Terraform mengevaluasi resource block sekali untuk setiap key `for_each`.
Ekspresi `each.key` menghasilkan nilai berbeda pada masing-masing resource
instance, sehingga tag Name dapat menjadi `demo-docker-a` dan `demo-docker-b`.

8. Mengapa URL belum menjawab HTTP segera setelah Terraform apply selesai?

Terraform baru menyediakan EC2 dan akses jaringan. Docker serta web container
belum dipasang atau dijalankan, sehingga belum ada proses yang mendengarkan port
80. Layanan HTTP baru tersedia setelah playbook Ansible selesai.

### Checkpoint 5 — inventory dan koneksi Ansible

1. Apa perbedaan inventory alias dengan `ansible_host`?

Inventory alias adalah nama logis yang digunakan Ansible untuk menyebut managed
host, misalnya `docker-a`. `ansible_host` adalah alamat jaringan yang benar-benar
dipakai untuk membuat koneksi SSH, misalnya public IP EC2. Alias dapat tetap sama
meskipun public IP berubah.

2. Mengapa remote user untuk AMI ini adalah `ubuntu`?

AMI Ubuntu resmi menyediakan user awal bernama `ubuntu` untuk login SSH. Public
key dari AWS key pair dipasang agar user tersebut dapat memverifikasi login.
Memakai user lain seperti `root` atau `ec2-user` akan gagal karena user default
bergantung pada jenis AMI.

3. Mengapa `ansible.builtin.ping` bukan ICMP ping biasa?

Module tersebut tidak mengirim paket ICMP. Ansible membuka koneksi SSH,
mengautentikasi remote user, mengirim module kecil, menjalankannya melalui
Python pada managed host, lalu menerima hasil `pong` dalam bentuk data
terstruktur.

4. Apa saja yang sudah terbukti ketika Ansible ping menghasilkan `pong`?

Hasil `pong` membuktikan bahwa inventory dapat dibaca, hostname tujuan dapat
di-resolve, port SSH dapat dijangkau, remote user dan private key benar, Python
tersedia pada managed host, serta Ansible dapat menjalankan module dan menerima
hasilnya. Ini belum membuktikan Docker atau aplikasi sudah berjalan.

5. Mengapa SSH manual diuji sebelum Ansible ping?

SSH manual memisahkan masalah koneksi dasar dari konfigurasi Ansible. Jika SSH
manual gagal, masalahnya kemungkinan berada pada public IP, Security Group,
route, remote user, private key, atau permission key. Jika SSH manual berhasil
tetapi Ansible gagal, pemeriksaan dapat difokuskan pada `ansible.cfg`, inventory,
atau konfigurasi efektif Ansible.

6. Mengapa inventory manual cukup untuk dua host tetapi kurang cocok untuk Auto
   Scaling Group?

Untuk dua EC2 dengan identitas stabil, menyalin dua public IP masih mudah.
Auto Scaling Group dapat menambah, mengganti, dan menghapus instance secara
otomatis sehingga IP dan jumlah host terus berubah. Inventory manual akan cepat
usang; dynamic inventory lebih cocok karena menemukan host dari API dan tag AWS.

7. Mengapa private key tidak disimpan langsung di inventory?

Inventory seharusnya berisi identitas host dan variable koneksi, bukan material
kredensial rahasia. Menaruh isi private key di inventory meningkatkan risiko key
terbaca, tersalin, atau masuk version control. Inventory cukup menunjuk lokasi
file key melalui konfigurasi, sedangkan file private key disimpan dengan
permission ketat pada control node.

8. Apa perbedaan hostname fact dengan alias inventory?

Alias inventory ditentukan pada control node agar manusia dan playbook mudah
menyebut target. Hostname fact dibaca dari konfigurasi sistem operasi managed
host. Karena berasal dari dua sumber berbeda, alias `docker-a` dapat memiliki
hostname OS seperti nama internal EC2 tanpa menimbulkan masalah.
