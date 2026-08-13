Jawab dengan bahasamu sendiri:

1. Apa perbedaan `10.20.0.0/16` dengan sebuah alamat IP?

`10.20.0.0/16` adalah blok jaringan yang mencakup sebuah rentang alamat IP, bukan satu alamat host. Sebuah alamat IP seperti `10.20.11.109` menunjuk satu interface atau resource tertentu di dalam rentang tersebut.

2. Mengapa VPC belum bisa menerima trafik internet?

Internet Gateway
+ route 0.0.0.0/0 menuju Internet Gateway
+ public IP pada resource
+ inbound security group yang sesuai

3. Mengapa mengaktifkan DNS tidak otomatis membuat VPC menjadi public?

DNS hanya menerjemahkan nama menjadi alamat IP. Ia tidak membuat route, public IP, gateway, atau membuka firewall.
4. Dari mana Terraform mengetahui ID VPC setelah `apply`?

AWS provider menerima ID VPC dari respons API setelah membuat resource, kemudian Terraform menyimpan ID tersebut ke remote state di S3.
5. Di mana state proyek ini disimpan?

di s3

### Pertanyaan refleksi subnet

1. Berapa banyak alamat dalam sebuah CIDR `/24`?
2. Mengapa kedua subnet harus memakai AZ berbeda untuk ALB?
3. Apa keuntungan mereferensikan `aws_vpc.webapp.id` daripada menulis
   `vpc-xxxx` secara manual?
4. Mengapa subnet ini belum benar-benar public?

1. 2^8 = 256
2. Karena masalah high availability, setidaknya ALB perlu 2 zone yg berbeda
3. Karena id bisa berubah jika VPC recreated
4. Belum ada Internet Gateway yang terpasang pada VPC,
dan route table subnet belum memiliki:
0.0.0.0/0 → Internet Gateway

### Pertanyaan refleksi routing

1. Mengapa Internet Gateway dipasang ke VPC, bukan dibuat satu per subnet?

Satu IGW cukup karena subnet memperoleh akses melalui route table masing-masing.

2. Apa fungsi route-table association?

Untuk mengaktifkan aturan route yg didefinisikan sebelumnya kepada sebuah subnet

3. Mengapa route `0.0.0.0/0` tidak menggantikan route `10.20.0.0/16 local`?
AWS menggunakan longest prefix match, yaitu route paling spesifik menang

4. Apakah membuat route ini otomatis memberi EC2 sebuah public IP?

Tidak

5. Apa perbedaan route table dengan security group?

Route table mendefinisikan traffic akan diarahkan kemana sementara security group adalah pembatasan atau semacam access rule untuk traffic berdasarkan kondisi tertentu

### Pertanyaan refleksi private subnet

1. Mengapa `map_public_ip_on_launch = false` saja belum cukup untuk
   mendefinisikan sebuah private subnet?

   Karena itu hanya mengatakan bahwa resource yg ada di subnet tersebut tdk perlu ditambahkan public ip otomatis. Yg diperlukan untuk agar private itu lbh ke arah konfigurasi routingnya
2. Bagaimana ALB di public subnet tetap dapat mencapai EC2 di app subnet?
   Semua route table VPC otomatis memiliki route `10.20.0.0/16 local`. Karena ALB dan EC2 berada dalam VPC yang sama, traffic dapat dirutekan secara internal selama Security Group mengizinkannya.

3. Bisakah EC2 di app subnet mengunduh package dari internet saat ini?
   EC2 tidak bisa mengakses internet karena private route table belum memiliki route menuju NAT Gateway. EC2 tetap dapat melakukan trafik outbound ke resource internal VPC.
4. Mengapa app subnet A dipasangkan dengan AZ public subnet A?
   Agar setiap Availability Zone memiliki lapisan public dan app-nya sendiri. Susunan ini mendukung high availability: jika satu AZ bermasalah, pasangan subnet di AZ lain masih tersedia. Jika nanti digunakan NAT Gateway per AZ, app subnet juga dapat memakai NAT di AZ yang sama sehingga tidak bergantung pada jalur lintas-AZ.
5. Apa yang harus ditambahkan jika EC2 private membutuhkan akses outbound ke
   internet tanpa menerima koneksi inbound dari internet?
   Tambahkan NAT Gateway di public subnet dan route 0.0.0.0/0 → NAT Gateway pada private route table. Untuk akses ke layanan AWS seperti S3, VPC Endpoint dapat digunakan tanpa NAT.

### Pertanyaan refleksi security group

1. Mengapa App SG mereferensikan ALB SG, bukan CIDR public subnet?

   Jawaban: Karena itu memastikan bahwa hanya resource atau network interface yang menggunakan ALB SG yang boleh menuju App. Identitas Security Group tetap berlaku walaupun alamat IP ALB berubah.

2. Mengapa App SG tidak boleh menerima HTTP langsung dari `0.0.0.0/0`?

   Jawaban: App itu private dan hanya boleh diakses melalui ALB. Jika memakai CIDR `0.0.0.0/0`, Security Group mengizinkan koneksi dari segala alamat IPv4. Rule itu sendiri tidak membuat App dapat dijangkau internet tanpa public IP dan route ke IGW, tetapi tetap terlalu terbuka dan melanggar desain berlapis kita.

3. Mengapa respons HTTP dari aplikasi tidak membutuhkan egress rule khusus?

   Jawaban: Security Group bersifat stateful. Ketika koneksi inbound dari ALB telah diizinkan, traffic balasan App untuk koneksi yang sama otomatis diizinkan tanpa egress rule khusus.

4. Apakah rule Security Group dapat membuat subnet private memiliki akses
   internet? Jelaskan hubungan Security Group dan route table.

   Jawaban: Tidak. Route table menentukan jalur yang tersedia, sedangkan Security Group memfilter traffic pada network interface resource. Koneksi hanya berhasil jika jalurnya tersedia dan Security Group mengizinkannya; Security Group tidak mengubah atau merestriksi route table.

5. Jika nanti port aplikasi berubah menjadi `8080`, rule mana saja yang harus
   berubah dan port mana yang tetap `80`?

   Jawaban: Ingress publik menuju ALB tetap memakai port `80`. Egress ALB menuju App dan ingress App dari ALB berubah menjadi port `8080`. Nantinya listener ALB tetap menerima port `80`, sedangkan target group meneruskan request ke port `8080` pada aplikasi.

### Pertanyaan refleksi EC2 private

1. Mengapa AMI dicari dengan data source daripada memakai AMI ID tutorial?

   Jawaban: Data source digunakan agar Terraform memilih AMI terbaru yang memenuhi kriteria di region aktif, daripada bergantung pada ID tutorial yang mungkin berasal dari region atau versi berbeda.

2. Mengapa EC2 dapat menjalankan `user_data.sh` walaupun tidak memiliki NAT?

   Jawaban:

   sebab itu jadi startup script dan di startup scriptnya tidak membutuhkan internet

3. Mengapa kita tidak mengisi `key_name`?

   Jawaban: Kita tidak memakai key_name karena desain ini tidak menyediakan SSH. EC2 dikelola otomatis dan tidak perlu menyimpan private key manual. Port 22 juga tidak dibuka.

4. Apakah `associate_public_ip_address = false` sendirian cukup menjadikan EC2
   private?

   Jawaban: Tidak. Subnet dikategorikan private karena route table-nya tidak memiliki route langsung menuju Internet Gateway. EC2 juga tidak memiliki public IP, sedangkan Security Group membatasi siapa yang boleh mengaksesnya.

5. Apa akibat `user_data_replace_on_change = true` ketika isi script berubah?

   Jawaban:
   user_data_replace_on_change = true berarti perubahan isi user_data.sh akan membuat Terraform mengganti instance, sehingga script dijalankan pada instance baru.

6. Mengapa belum bisa menguji halaman web langsung dari laptop?

   Jawaban: Pada tahap Checkpoint 7, halaman belum bisa diuji dari laptop karena EC2 private hanya menerima traffic dari ALB SG, sedangkan ALB, target group, dan listener belum dibuat. NAT Gateway tidak dibutuhkan untuk traffic inbound ini. Setelah Checkpoint 8 selesai, halaman dapat diakses melalui DNS publik ALB.

### Pertanyaan refleksi ALB

1. Mengapa ALB ditempatkan di public subnet sedangkan EC2 tetap di private
   subnet?

   Jawaban:

   Karena kita mau EC2 hanya bisa diakses via ALB bukan langsung face ke internet

2. Apa perbedaan listener dengan target group?

   Jawaban:

   Listener menerima koneksi pada port dan protokol tertentu, kemudian menentukan aksi routing. Target group berisi kumpulan backend beserta port dan konfigurasi health check-nya.

3. Mengapa internet-facing ALB membutuhkan dua public subnet di Availability
   Zone berbeda?

   Jawaban:

   Karena AWS mengharapkan high availability pada ALB dengan minimal di 2 zone yg berbeda

4. Apa yang terjadi jika salah satu EC2 gagal health check?

   Jawaban:

   ALB berhenti memilih instance yang gagal health check dan hanya meneruskan request ke target yang sehat. Route table tidak berubah. Jika semua target tidak sehat, ALB dapat melakukan fail-open dan tetap mengirim traffic ke seluruh target.

5. Apakah keberadaan ALB membuat EC2 memiliki public IP atau menjadi public?

   Jawaban:

   EC2 tidak menjadi public maupun memiliki public IP. ALB hanya sebagai source untuk mengakses apa yg diexpose oleh EC2 tersebut secara terpusat

6. Mengapa NAT Gateway tidak diperlukan agar laptop dapat menerima halaman dari
   EC2 melalui ALB?

   Jawaban:

   NAT hanya diperlukan ketika EC2 private memulai koneksi menuju internet. Dalam alur ini ALB memulai koneksi internal menuju EC2, lalu respons EC2 otomatis diizinkan oleh Security Group yang stateful. Koneksi pengguna ditangani ALB melalui Internet Gateway.
