# Jawaban Refleksi

Tuliskan jawaban dengan bahasamu sendiri setelah menyelesaikan setiap checkpoint.

## Checkpoint 0

1. Apa perbedaan Free Tier eligible, service quota, dan saldo kredit AWS?
2. Mengapa lab harus dihancurkan setelah sesi selesai?
3. Mengapa tiga instance keluarga T membutuhkan quota sedikitnya 6 vCPU?

## Checkpoint 1

1. Mengapa state lab k3s memakai backend key yang berbeda dari lab Docker?
2. Mengapa token k3s tidak boleh menjadi variable atau output Terraform?
3. Mengapa versi provider dan versi k3s perlu dipin secara terpisah?

## Checkpoint 2

1. Mengapa AMI `amd64` tidak cocok untuk instance `t4g`?
2. Mengapa server membutuhkan RAM lebih besar daripada agent?
3. Mengapa ketiga node memakai satu resource block dengan map `for_each`?

## Checkpoint 3

1. Mengapa berada di VPC yang sama belum otomatis berarti port antarnode terbuka?
2. Apa fungsi Security Group self-reference?
3. Mengapa UDP 8472 tidak boleh dibuka ke internet?
4. Mengapa k3s menggunakan private IP untuk komunikasi cluster?

## Checkpoint 4

1. Mengapa Ansible tetap memakai public IP dalam lab ini?
2. Apa perbedaan group `k3s_server`, `k3s_agents`, dan group children?
3. Mengapa setiap node harus mempunyai hostname unik?

## Checkpoint 5

1. Mengapa installer diunduh dengan `get_url`, bukan langsung `curl | sh`?
2. Mengapa k3s tidak memerlukan instalasi Docker?
3. Mengapa server harus selesai sebelum agent dijalankan?
4. Mengapa token diberi `no_log` tetapi tetap tersimpan pada managed host?

## Checkpoint 6

1. Apa arti node `Ready`?
2. Mengapa tiga pod belum tentu otomatis tersebar ke tiga node?
3. Apa perbedaan Deployment, Pod, dan Service NodePort?
4. Mengapa `kubectl apply` tidak dikelola Terraform pada lab ini?

## Checkpoint 7

1. Apa yang harus menghasilkan `changed=0` pada run kedua?
2. Mengapa health check tidak boleh dilaporkan sebagai perubahan?
3. Apa yang akan hilang ketika `terraform destroy` dijalankan?

