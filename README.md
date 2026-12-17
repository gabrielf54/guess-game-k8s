# Jogo de Adivinhação no Kubernetes

Trabalho prático da Unidade 2 (Kubernetes) da disciplina de Conteinerização com Kubernetes.

Este trabalho refaz no Kubernetes o [trabalho da Unidade 1](https://github.com/gabrielf54/guess-game-docker), que rodava o jogo [fams/guess_game](https://github.com/fams/guess_game) com Docker Compose. O jogo tem um backend Flask (Python 3.12), um frontend React (Node 18) servido pelo NGINX e um banco Postgres. **O código da aplicação não foi alterado.**

- Tudo o que é aplicado no cluster fica em [`k8s/`](k8s).
- As imagens já estão no Docker Hub, então **não é preciso construir nada**:
  - [`gabrielf54/guess-game-backend:1.0.0`](https://hub.docker.com/r/gabrielf54/guess-game-backend)
  - [`gabrielf54/guess-game-frontend:1.0.0`](https://hub.docker.com/r/gabrielf54/guess-game-frontend)
- Para instalar, há o chart Helm (bônus) e os mesmos objetos em YAML puro, para quem usa só o `kubectl`.
- O backend tem **HPA**: varia de 2 a 6 réplicas conforme o uso de CPU.

## Como rodar

### Pré-requisitos

- Docker
- [k3d](https://k3d.io) v5.4 ou mais novo
- `kubectl`
- [Helm](https://helm.sh) 3 ou mais novo (opcional: sem ele, use o caminho B)

### 1. Baixe o repositório

```bash
git clone https://github.com/gabrielf54/guess-game-k8s.git
cd guess-game-k8s
```

### 2. Crie o cluster

```bash
k3d cluster create --config k8s/k3d-cluster.yaml
kubectl get nodes          # 1 server e 2 agents, todos Ready
```

O arquivo [`k8s/k3d-cluster.yaml`](k8s/k3d-cluster.yaml) cria o cluster `guess-game` com 1 server e 2 agents. Ele liga a porta **30080** do computador ao NodePort **30080** do frontend.

Se a porta 30080 do computador estiver ocupada, troque `30080:30080` no arquivo por outra porta livre (por exemplo, `30090:30080`) e use essa porta no passo 4.

Se você já tem um cluster k3d (o da máquina virtual do curso, por exemplo), pule este passo e acesse pelo `port-forward`, como mostra o passo 4.

### 3. Instale o jogo

Escolha **um** dos caminhos.

**A. Com Helm (recomendado)**

```bash
helm install guess-game k8s/helm/guess-game -n guess-game --create-namespace --wait
```

**B. Sem Helm, com `kubectl`**

```bash
kubectl apply -f k8s/manifests/
kubectl -n guess-game rollout status deploy/guess-game-backend
kubectl -n guess-game rollout status deploy/guess-game-frontend
```

Na primeira vez, o cluster baixa as imagens do Docker Hub, o que leva um ou dois minutos. Depois, confira:

```bash
kubectl -n guess-game get pods,svc,hpa,pvc
```

O resultado esperado:

- 1 pod `guess-game-postgres-0`, 2 pods `guess-game-backend-*` e 2 pods `guess-game-frontend-*`, todos `Running` e `1/1`.
- O HPA mostra `cpu: <n>%/50%`. Logo depois da instalação ele mostra `<unknown>` por cerca de um minuto, até chegar a primeira medida de CPU.

### 4. Acesse o jogo

- **No cluster criado no passo 2:** abra **http://localhost:30080**.
- **Em outro cluster**, ou se a porta 30080 estiver ocupada, use port-forward:

  ```bash
  kubectl -n guess-game port-forward svc/guess-game-frontend 8081:80
  ```

  Deixe o comando rodando e abra **http://localhost:8081**.

Para jogar:

1. Em **Maker**, digite uma senha e envie. Guarde o `game_id`.
2. Em **Breaker**, informe o `game_id` e tente adivinhar a senha.

Pela linha de comando (troque `30080` por `8081` se estiver usando port-forward):

```bash
curl -X POST -H "Content-Type: application/json" -d '{"password":"kubernetes"}' http://localhost:30080/api/create
# {"game_id":"<id>"}
curl -X POST -H "Content-Type: application/json" -d '{"guess":"kubernetez"}' http://localhost:30080/api/guess/<id>
curl -X POST -H "Content-Type: application/json" -d '{"guess":"kubernetes"}' http://localhost:30080/api/guess/<id>
# {"result":"Correct"}
```

### 5. Remova

```bash
helm uninstall guess-game -n guess-game     # caminho A
kubectl delete -f k8s/manifests/            # caminho B
k3d cluster delete guess-game               # apaga o cluster inteiro
```

O `helm uninstall` mantém o volume do banco (PVC): se você instalar o jogo de novo, os jogos criados antes continuam lá. Para apagar os dados, rode `kubectl delete namespace guess-game`. O `kubectl delete -f k8s/manifests/` apaga o namespace, e com ele o volume.

## Arquitetura

```
navegador
   │  http://localhost:30080  (NodePort 30080, ou port-forward)
   ▼
Service guess-game-frontend (NodePort)
   ▼
Deployment guess-game-frontend: NGINX x2
   │  serve o React e repassa /api/* para o backend
   ▼
Service guess-game-backend (ClusterIP :5000)          ◄── HPA: 2 a 6 réplicas pela CPU
   ▼
Deployment guess-game-backend: Flask + gunicorn
   │  (a NetworkPolicy só deixa o backend chegar ao banco)
   ▼
Service guess-game-postgres (ClusterIP :5432)
   ▼
StatefulSet guess-game-postgres ──► PVC data-guess-game-postgres-0 (1Gi, local-path)
```

## Componentes instalados

### Objetos do jogo (namespace `guess-game`)

| Objeto | Nome | Para que serve |
|---|---|---|
| Namespace | `guess-game` | Separa o jogo do resto do cluster. |
| Secret | `guess-game-db` | Nome do banco, usuário e senha do Postgres. O banco e o backend leem daqui. |
| ConfigMap | `guess-game-postgres-init` | Script SQL que cria a tabela `game` quando o volume do banco é criado. |
| StatefulSet | `guess-game-postgres` | O Postgres (`postgres:16.16-alpine`), com 1 réplica e volume próprio. |
| PersistentVolumeClaim | `data-guess-game-postgres-0` | Volume de 1Gi com os dados do banco, criado pelo `volumeClaimTemplates` do StatefulSet. |
| Service (ClusterIP) | `guess-game-postgres` | Endereço fixo do banco dentro do cluster (porta 5432). |
| NetworkPolicy | `guess-game-postgres` | Só os pods do backend abrem conexão com o banco. |
| Deployment | `guess-game-backend` | A API Flask, rodando com o gunicorn (2 workers por pod). |
| Service (ClusterIP) | `guess-game-backend` | Distribui as requisições entre os pods do backend que estão prontos (porta 5000). |
| HorizontalPodAutoscaler | `guess-game-backend` | Muda o número de réplicas do backend entre 2 e 6, mirando 50% de CPU. |
| ConfigMap | `guess-game-frontend-nginx` | Configuração do NGINX: serve o React e faz o proxy de `/api` para o backend. |
| Deployment | `guess-game-frontend` | O NGINX com o build do React, em 2 réplicas. |
| Service (NodePort) | `guess-game-frontend` | Expõe o frontend na porta 30080 de todos os nós. |

### O que o jogo usa do cluster

O k3s já traz estes componentes. O trabalho não instala nenhum outro.

| Componente | Para que serve aqui |
|---|---|
| metrics-server | Mede a CPU dos pods. O HPA depende dele: `kubectl top pods` deve funcionar. |
| local-path-provisioner | StorageClass padrão (`local-path`), que cria o volume do Postgres num diretório do nó. |
| CoreDNS | Resolve os nomes dos Services (`guess-game-backend`, `guess-game-postgres`). |
| Controlador de NetworkPolicy do k3s | Aplica a NetworkPolicy do banco. |

O Traefik, ingress-controller padrão do k3s, fica desligado no `k8s/k3d-cluster.yaml`: o frontend é acessado direto pela porta do NodePort.

### Estrutura da pasta `k8s/`

| Caminho | O que é |
|---|---|
| `k8s/k3d-cluster.yaml` | Configuração do cluster k3d: 1 server, 2 agents, porta 30080 → NodePort 30080, Traefik desligado. |
| `k8s/helm/guess-game/` | Chart Helm com todos os objetos. Os valores ajustáveis ficam em `values.yaml`. |
| `k8s/manifests/` | Os mesmos objetos em YAML puro, para o `kubectl apply`. |
| `k8s/gerar-manifests.sh` | Gera `k8s/manifests/guess-game.yaml` a partir do chart (`helm template`). |

Os manifestos YAML são gerados a partir do chart, então os dois caminhos de instalação criam exatamente os mesmos objetos.

## Decisões de design

### Do Docker Compose para o Kubernetes

| Unidade 1 (Compose) | Unidade 2 (Kubernetes) |
|---|---|
| serviço `db` + volume `pgdata` | StatefulSet + PVC (`volumeClaimTemplates`) |
| serviço `backend` com `replicas: 3` | Deployment + HPA (2 a 6 réplicas) |
| `upstream` do NGINX fazendo round robin | Service ClusterIP do backend: o kube-proxy distribui as conexões entre os pods |
| `restart: unless-stopped` | O Kubernetes recria o container ou o pod sozinho |
| `healthcheck` | `readinessProbe` e `livenessProbe` |
| `depends_on: service_healthy` | `initContainer` que espera o Postgres responder (no backend) e o DNS do backend (no frontend) |
| variáveis no `.env` | `values.yaml` do Helm e um Secret para a senha |
| redes `internal` | NetworkPolicy no banco |
| porta 8000 publicada | Service NodePort (ou port-forward) |

### Banco: StatefulSet com volume próprio

O Postgres roda como **StatefulSet**. Assim o pod `guess-game-postgres-0` mantém o nome e se liga sempre ao mesmo PVC, mesmo quando é recriado. O volume usa a StorageClass padrão do cluster (`local-path` no k3d). A variável `PGDATA` aponta para uma subpasta do volume, porque o `initdb` exige um diretório vazio.

O script do ConfigMap `guess-game-postgres-init` é montado em `/docker-entrypoint-initdb.d` e roda uma vez, quando o volume nasce. Ele cria a tabela `game` antes de os backends subirem. Sem isso, várias réplicas rodando o `CREATE TABLE IF NOT EXISTS` da aplicação ao mesmo tempo podem dar erro de chave duplicada no Postgres.

### Backend: probes, initContainer e a reconexão com o banco

- **initContainer `wait-for-postgres`**: roda `pg_isready` até o banco responder. A aplicação conecta no banco ao subir e cai se ele não estiver pronto.
- **readinessProbe** (`GET /health`): o pod só recebe tráfego do Service quando o Flask responde.
- **livenessProbe** (`scripts/healthcheck.py`): a aplicação abre **uma** conexão com o Postgres ao subir e não reconecta. Se o banco reinicia, o `/health` continua respondendo "ok", mas toda jogada dá erro 500. O script, que veio da Unidade 1 e já está na imagem, faz uma jogada de verdade num jogo-sentinela (`game_id = healthcheck`). Depois de 3 falhas seguidas, o kubelet reinicia o container, que abre uma conexão nova. Nos testes, depois de reiniciar o Postgres, o jogo voltou sozinho em menos de 1 minuto.
- **`preStop: sleep 5`**: quando um pod vai parar (numa atualização ou quando o HPA reduz réplicas), ele primeiro sai do Service e só depois o gunicorn recebe o sinal de parada. Sem isso, algumas requisições caíam num pod que já estava parando e davam 502.
- **Rolling update com `maxUnavailable: 0`**: um pod novo precisa ficar pronto antes de um antigo sair. Nos testes, a troca da versão do backend com o jogo em uso deu 0 erros em 567 requisições.

### HPA (autoscale) do backend

```yaml
minReplicas: 2
maxReplicas: 6
metrics: cpu, averageUtilization: 50     # 50% do requests.cpu (200m) = 100m por pod
behavior:
  scaleUp:   stabilizationWindowSeconds: 60
  scaleDown: stabilizationWindowSeconds: 60
```

- O HPA calcula a porcentagem sobre o `resources.requests.cpu` do container. Por isso o backend declara `requests.cpu: 200m` e `limits.cpu: 500m`. Sem o `requests`, o HPA mostra `<unknown>` e não escala.
- **Mínimo de 2 réplicas**: se um pod cair, o outro continua atendendo.
- **Janela de 60 s para aumentar**: ao subir, um pod gasta CPU por alguns segundos carregando a aplicação. Sem essa janela, o pico de um pod reiniciando fazia o HPA criar réplicas sem haver carga.
- **Janela de 60 s para reduzir**: o padrão do Kubernetes é 300 s. Com 60 s, o efeito aparece mais rápido na demonstração.
- Quando o HPA está ligado, o Deployment não define `replicas`. Quem controla o número de pods é o HPA, e um `helm upgrade` não volta o número de réplicas ao valor do arquivo.

### Frontend e acesso

O NGINX da imagem do frontend é configurado por um ConfigMap montado em `/etc/nginx/conf.d/default.conf`. A configuração da Unidade 1 usava o DNS interno do Docker (`127.0.0.11`), que não existe no Kubernetes. A nova faz `proxy_pass http://guess-game-backend:5000/`: o nome do Service é resolvido pelo CoreDNS, e o Service distribui as conexões entre os pods do backend. Como o NGINX abre uma conexão nova a cada requisição, as requisições se espalham entre as réplicas. No teste de carga com 6 réplicas, cada pod atendeu cerca de 1/6 das requisições.

O NGINX procura o endereço do backend no DNS ao subir e cai se não o encontra, o que acontece num cluster recém-criado, enquanto o CoreDNS ainda não está pronto. Por isso o pod do frontend tem o initContainer `wait-for-backend-dns`, que roda `nginx -t` com a mesma configuração até o nome resolver. Só então o NGINX sobe, sem reinícios.

O React chama a API em `/api`, no mesmo endereço que entregou a página. Por isso não há CORS e o backend não fica exposto fora do cluster.

O frontend é exposto por um **Service NodePort** na porta fixa 30080. O `k8s/k3d-cluster.yaml` liga essa porta à porta 30080 do computador. Em qualquer outro cluster, o `kubectl port-forward` funciona sem configuração extra. Para usar só port-forward, instale com `--set frontend.service.type=ClusterIP`.

### Segredo e NetworkPolicy

- A senha do banco fica num **Secret**, lido pelo Postgres (`envFrom`) e pelo backend (`secretKeyRef`). O valor padrão serve para o trabalho. Para trocá-lo na instalação, use `--set postgres.auth.password=<senha>`.
- A **NetworkPolicy** `guess-game-postgres` aceita conexões na porta 5432 só dos pods do backend, como a rede `data` da Unidade 1. Nos testes, o pod do frontend não conseguiu abrir conexão com o banco, e o do backend conseguiu.

### Imagens

As imagens vêm dos mesmos `Dockerfile` e `frontend/Dockerfile` da Unidade 1:

- **backend**: `python:3.12-slim` com o gunicorn.
- **frontend**: build do React com `node:18`, entregue por `nginx:alpine`.

Elas foram publicadas para **amd64 e arm64**, para rodar também em Mac com processador Apple. O script [`scripts/publicar-imagens.sh`](scripts/publicar-imagens.sh) faz o build e a publicação:

```bash
docker login
sh scripts/publicar-imagens.sh <usuario-docker-hub> 1.0.0
```

## Como testar o que foi pedido

### HPA (autoscale)

Gere carga no backend com um pod temporário. Ele dispara 20 laços de requisições por 3 minutos e depois termina sozinho:

```bash
kubectl -n guess-game run carga --image=busybox:1.36 --restart=Never -- \
  sh -c 'for i in $(seq 1 20); do (while true; do wget -q -O /dev/null http://guess-game-frontend/api/health; done) & done; sleep 180'

kubectl -n guess-game get hpa -w      # Ctrl+C para sair
```

Em 1 a 2 minutos, `REPLICAS` sobe de 2 para até 6. Uns 2 minutos depois de a carga acabar, volta para 2. No teste, a CPU chegou a 245% da meta e o HPA foi a 6 réplicas em cerca de 1min40; terminada a carga, voltou a 2 réplicas em menos de 2 minutos. Depois, remova o pod de carga:

```bash
kubectl -n guess-game delete pod carga
```

### Balanceamento entre os pods do backend

```bash
kubectl -n guess-game logs -l app.kubernetes.io/component=backend --prefix --tail=5
```

Cada linha mostra o pod que atendeu a requisição.

### Recuperação automática

```bash
# o processo principal de um backend morre: o kubelet reinicia o container (RESTARTS sobe)
kubectl -n guess-game exec deploy/guess-game-backend -c backend -- sh -c 'kill 1'

# um pod é apagado: o Deployment cria outro no lugar
kubectl -n guess-game get pods -l app.kubernetes.io/component=backend -o name | head -n 1 | xargs kubectl -n guess-game delete --wait=false

kubectl -n guess-game get pods -w
```

### Persistência e reinício do banco

```bash
# crie um jogo e guarde o game_id; depois apague o pod do banco
kubectl -n guess-game delete pod guess-game-postgres-0
kubectl -n guess-game get pods -w
```

O StatefulSet recria o pod com o mesmo volume. Em menos de 1 minuto, a livenessProbe reinicia os backends, que reconectam, e o `game_id` criado antes volta a funcionar.

### NetworkPolicy

```bash
kubectl -n guess-game exec deploy/guess-game-frontend -- sh -c 'nc -z -w 3 guess-game-postgres 5432 && echo conectou || echo bloqueado'
# bloqueado
```

## Como atualizar um componente

A troca é sempre pela tag da imagem. O Kubernetes faz o rolling update, um pod por vez e sem derrubar o jogo.

Para testar, o Docker Hub tem as tags `1.0.1` do backend e do frontend. Elas têm o mesmo conteúdo da `1.0.0` e existem só para demonstrar a atualização.

**Com Helm:**

```bash
helm upgrade guess-game k8s/helm/guess-game -n guess-game --reuse-values --set backend.image.tag=1.0.1 --wait
helm upgrade guess-game k8s/helm/guess-game -n guess-game --reuse-values --set frontend.image.tag=1.0.1 --wait

helm history guess-game -n guess-game
helm rollback guess-game 1 -n guess-game --wait      # volta para a revisão 1 (a instalação)
```

**Com `kubectl`:**

```bash
kubectl -n guess-game set image deploy/guess-game-backend backend=docker.io/gabrielf54/guess-game-backend:1.0.1
kubectl -n guess-game rollout status deploy/guess-game-backend
kubectl -n guess-game rollout undo deploy/guess-game-backend      # volta a versão anterior
```

Para mudar o padrão de vez, troque a tag em `k8s/helm/guess-game/values.yaml` e rode `sh k8s/gerar-manifests.sh`.

No Postgres, a troca de versão menor (16.x → 16.y) é só a tag, com `--set postgres.image.tag=<tag nova>`. A troca de versão maior (16 → 17) muda o formato dos arquivos de dados e exige migrar os dados antes (`pg_dump`/`pg_restore`).

## Código da aplicação sem alteração

O histórico do repositório original foi preservado. Para conferir que o código da aplicação não mudou desde o último commit do autor original (`2c15943`):

```bash
git diff --stat 2c15943 HEAD -- guess repository run.py requirements.txt start-backend.sh frontend/src frontend/public frontend/package.json frontend/package-lock.json
# (saída vazia)
```

O `docker-compose.yml` e o `.env` da Unidade 1 continuam no repositório e ainda funcionam (`docker compose up -d --build`). O README original do jogo está em [README-ORIGINAL.md](README-ORIGINAL.md).

### Limitação conhecida (da aplicação)

`POST /api/guess/<id>` com um `game_id` que não existe devolve erro 500 em vez de 404. Com o Postgres, a aplicação recebe `None` do banco, e o tratamento de erro dela só cobre `KeyError`. Corrigir isso exigiria mudar o código da aplicação.

## Uso de IA

Desenvolvi este projeto com o Claude Code (Anthropic) como assistente.
