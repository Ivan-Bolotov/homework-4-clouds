# ДЗ №4 «Облака»

Болотов Иван Андреевич, группа 262. Ожидаю **8 баллов и +1 за Terraform**.

## 4 и 6 баллов

- [Консоль Yandex Cloud](screenshots/01-console.webp)
- [Сеть `hw4-network`](screenshots/02-network.webp) и [подсеть `10.67.228.224/28`](screenshots/03-subnet.webp)
- [ВМ `hv4-wm-67`](screenshots/04-vm.webp) в этой подсети. Внутренний IP — `10.67.228.228`, публичный — `84.201.134.78`.
- [SSH: вывод `hostname` и `ip -brief address`](screenshots/05-ssh.png)

## 8 баллов

```mermaid
flowchart LR
    Client["Клиент"] -->|"HTTP :80"| ALB["hw4-alb-67 · 89.169.158.78"]
    ALB -->|"HTTP :8080"| A["hw4-web-67a · 10.67.230.231"]
    ALB -->|"HTTP :8080"| B["hw4-web-67b · 10.67.228.229"]
```

Балансировщик проверяет `GET /` на порту 8080. Группа `hw4-backends-67` открывает TCP/8080 только для группы балансировщика и TCP/22 только для `10.67.228.228/32`. [У обеих веб-ВМ нет публичного IP](screenshots/08-private-vms.webp).

1. Из 16 запросов к балансировщику по 8 обработала каждая ВМ.
2. После остановки `hw4-web` на первой ВМ все 16 запросов обработала вторая. Затем первый сервис снова запущен. [Скриншот](screenshots/07-failover.webp)
3. Прямые запросы с `hv4-wm-67` к `10.67.230.231:8080` и `10.67.228.229:8080` оба дали тайм-аут (`curl`: код 28).

Выдержка из вывода проверок 1 и 3:

```text
8 Hello from hw4-web-67a
8 Hello from hw4-web-67b

hv4-wm-67
10.67.230.231 port 8080
curl: (28) Connection timed out after 3002 milliseconds
10.67.228.229 port 8080
curl: (28) Connection timed out after 3002 milliseconds
```

## Terraform

Команды запускаются из корня репозитория.

[Конфигурация уровня 8](level8.tf) использует сеть и подсеть уровня 6. Для развёртывания укажите в файле ID своего облака, каталога, сети и подсети. При использовании другой подсети также обновите CIDR в группе балансировщика и адрес ВМ для SSH. Задайте `YC_TOKEN` и `TF_VAR_ssh_public_key` (содержимое файла `.pub`).

```sh
terraform init
terraform plan
terraform apply
# После демонстрации
terraform destroy
```
