# Jogo de Adivinhação no Kubernetes

Trabalho prático da Unidade 2 de Conteinerização com Kubernetes.

Aqui eu refiz no Kubernetes o [trabalho da Unidade 1](https://github.com/gabrielf54/guess-game-docker), que subia o jogo [fams/guess_game](https://github.com/fams/guess_game) com Docker Compose. São três partes: backend Flask, frontend React servido pelo NGINX e banco Postgres. Não mexi no código da aplicação.

Os arquivos do Kubernetes estão na pasta [`k8s/`](k8s). As imagens já estão no meu Docker Hub, então não precisa fazer build:

- [`gabrielf54/guess-game-backend:1.0.0`](https://hub.docker.com/r/gabrielf54/guess-game-backend)
- [`gabrielf54/guess-game-frontend:1.0.0`](https://hub.docker.com/r/gabrielf54/guess-game-frontend)

Dá para instalar com o chart Helm (o bônus) ou com os YAML puros, só com `kubectl`. O backend tem HPA, de 2 a 6 réplicas.

## Como rodar

Precisa de Docker, [k3d](https://k3d.io) (v5.4 ou mais novo), `kubectl` e, se for usar o caminho A, [Helm](https://helm.sh) 3 ou mais novo.

### 1. Clonar

```bash
git clone https://github.com/gabrielf54/guess-game-k8s.git
cd guess-game-k8s
```

### 2. Criar o cluster

```bash
k3d cluster create --config k8s/k3d-cluster.yaml
kubectl get nodes          # 1 server e 2 agents, todos Ready
```

O [`k8s/k3d-cluster.yaml`](k8s/k3d-cluster.yaml) cria o cluster `guess-game` e liga a porta 30080 do computador ao NodePort 30080 do frontend. Se essa porta estiver ocupada, troque o `30080:30080` do arquivo por outra (ex.: `30090:30080`).

Se você já tiver um cluster k3d rodando (o da VM do curso, por exemplo), pode pular este passo e acessar por port-forward no passo 4.

### 3. Instalar

Use um dos dois caminhos.

A. Com Helm:

```bash
helm install guess-game k8s/helm/guess-game -n guess-game --create-namespace --wait
```

B. Só com `kubectl`:

```bash
kubectl apply -f k8s/manifests/
kubectl -n guess-game rollout status deploy/guess-game-backend
kubectl -n guess-game rollout status deploy/guess-game-frontend
```

Na primeira vez demora um ou dois minutos, porque o cluster baixa as imagens. Para conferir:

```bash
kubectl -n guess-game get pods,svc,hpa,pvc
```

Tem que aparecer o `guess-game-postgres-0`, 2 pods do backend e 2 do frontend, todos `Running`. O HPA mostra `<unknown>` no primeiro minuto, até o metrics-server ter a primeira medida de CPU.

### 4. Acessar

No cluster do passo 2, abra http://localhost:30080.

Em outro cluster, ou se a porta estiver ocupada, use port-forward e abra http://localhost:8081:

```bash
kubectl -n guess-game port-forward svc/guess-game-frontend 8081:80
```

Na VM do curso, que não tem navegador, dá para testar com os `curl` abaixo, de dentro da VM. Para jogar no navegador do seu computador, use o IP da VM na rede host-only (veja com `ip addr`): http://192.168.56.101:30080, por exemplo. Com port-forward, acrescente `--address 0.0.0.0` ao comando, senão ele só aceita conexões de dentro da VM.

No jogo, crie uma senha em Maker, anote o `game_id` e tente adivinhar em Breaker. Também dá para testar pelo terminal (com port-forward, troque 30080 por 8081):

```bash
curl -X POST -H "Content-Type: application/json" -d '{"password":"kubernetes"}' http://localhost:30080/api/create
# {"game_id":"<id>"}
curl -X POST -H "Content-Type: application/json" -d '{"guess":"kubernetez"}' http://localhost:30080/api/guess/<id>
curl -X POST -H "Content-Type: application/json" -d '{"guess":"kubernetes"}' http://localhost:30080/api/guess/<id>
# {"result":"Correct"}
```

### 5. Remover

```bash
helm uninstall guess-game -n guess-game     # caminho A
kubectl delete -f k8s/manifests/            # caminho B
k3d cluster delete guess-game               # apaga o cluster inteiro
```

O `helm uninstall` não apaga o PVC do banco, então os jogos continuam lá se você instalar de novo. Para apagar tudo, rode `kubectl delete namespace guess-game`. O caminho B já apaga o namespace junto.

## O que foi instalado

O fluxo é: navegador → Service do frontend (NodePort 30080) → NGINX → Service do backend → Flask → Service do Postgres → Postgres.

Tudo fica no namespace `guess-game`:

| Objeto | Nome | Função |
|---|---|---|
| Secret | `guess-game-db` | banco, usuário e senha do Postgres |
| ConfigMap | `guess-game-postgres-init` | SQL que cria a tabela `game` |
| StatefulSet | `guess-game-postgres` | Postgres 16 com 1 réplica |
| PVC | `data-guess-game-postgres-0` | volume de 1Gi do banco |
| Service ClusterIP | `guess-game-postgres` | acesso ao banco na porta 5432 |
| NetworkPolicy | `guess-game-postgres` | só o backend acessa o banco |
| Deployment | `guess-game-backend` | API Flask com gunicorn |
| Service ClusterIP | `guess-game-backend` | acesso ao backend na porta 5000 |
| HPA | `guess-game-backend` | 2 a 6 réplicas, meta de 50% de CPU |
| ConfigMap | `guess-game-frontend-nginx` | configuração do NGINX |
| Deployment | `guess-game-frontend` | NGINX com o React, 2 réplicas |
| Service NodePort | `guess-game-frontend` | expõe o frontend na porta 30080 |

Não instalei nada no cluster além disso. Uso o que já vem no k3s: metrics-server (para o HPA), local-path-provisioner (para o volume do banco), CoreDNS e o controlador de NetworkPolicy. Desliguei o Traefik no `k3d-cluster.yaml`, porque não uso Ingress.

Na pasta `k8s/` ficam o `k3d-cluster.yaml`, o chart em `helm/guess-game/` e os YAML puros em `manifests/`. Os YAML puros são gerados do chart pelo `k8s/gerar-manifests.sh` (`helm template`), então os dois caminhos criam os mesmos objetos.

## Do Compose para o Kubernetes

| Unidade 1 (Compose) | Unidade 2 (Kubernetes) |
|---|---|
| serviço `db` com volume | StatefulSet com PVC |
| backend com `replicas: 3` | Deployment com HPA |
| round robin no `upstream` do NGINX | Service do backend |
| `restart: unless-stopped` | o próprio Kubernetes recria container e pod |
| `healthcheck` | readinessProbe e livenessProbe |
| `depends_on` | initContainers |
| `.env` | `values.yaml` e Secret |
| redes `internal` | NetworkPolicy |
| porta 8000 publicada | Service NodePort |

Alguns detalhes que precisei resolver:

- Banco: o Postgres é um StatefulSet, assim o pod `guess-game-postgres-0` volta sempre com o mesmo volume. O ConfigMap de init cria a tabela antes de o backend subir; sem ele, várias réplicas tentando criar a tabela ao mesmo tempo podem dar erro de chave duplicada.
- Backend: um initContainer espera o Postgres responder (`pg_isready`), porque a aplicação cai se não conseguir conectar ao subir. A aplicação também não reconecta se o banco reiniciar: o `/health` continua ok, mas as jogadas dão erro 500. Por isso a livenessProbe usa o `scripts/healthcheck.py` da Unidade 1, que faz uma jogada de verdade; se falhar 3 vezes, o kubelet reinicia o container.
- Atualização sem erro: o backend e o frontend usam `maxUnavailable: 0` e um `preStop` de 5 segundos, para o pod sair do Service antes de parar.
- Frontend: a configuração do NGINX da Unidade 1 usava o DNS do Docker (`127.0.0.11`), então ela é substituída por um ConfigMap que manda o `/api` para o Service `guess-game-backend`. O NGINX não sobe se não achar esse nome no DNS, o que acontecia logo depois de criar o cluster. O initContainer `wait-for-backend-dns` roda `nginx -t` até o nome resolver.
- HPA: a porcentagem é calculada sobre o `requests.cpu` do backend (200m). Coloquei janela de 60 s para subir, porque o pico de CPU de um pod iniciando fazia o HPA escalar à toa, e 60 s para descer (o padrão é 300 s), para ver o resultado mais rápido.
- Senha: fica no Secret. Dá para trocar com `--set postgres.auth.password=<senha>`.

As imagens vêm dos mesmos Dockerfiles da Unidade 1 e foram publicadas para amd64 e arm64 com o [`scripts/publicar-imagens.sh`](scripts/publicar-imagens.sh):

```bash
docker login
sh scripts/publicar-imagens.sh <usuario-docker-hub> 1.0.0
```

## Testes

### HPA

Este pod gera carga no backend por 3 minutos:

```bash
kubectl -n guess-game run carga --image=busybox:1.36 --restart=Never -- \
  sh -c 'for i in $(seq 1 20); do (while true; do wget -q -O /dev/null http://guess-game-frontend/api/health; done) & done; sleep 180'

kubectl -n guess-game get hpa -w      # Ctrl+C para sair
```

Em um ou dois minutos as réplicas sobem para até 6, e voltam para 2 uns minutos depois que a carga acaba. Depois apague o pod:

```bash
kubectl -n guess-game delete pod carga
```

### Balanceamento

```bash
kubectl -n guess-game logs -l app.kubernetes.io/component=backend --prefix --tail=5
```

O prefixo de cada linha mostra qual pod atendeu.

### Recuperação

```bash
# mata o processo principal de um backend: o container reinicia (RESTARTS sobe)
kubectl -n guess-game exec deploy/guess-game-backend -c backend -- sh -c 'kill 1'

# apaga um pod do backend: o Deployment cria outro
kubectl -n guess-game get pods -l app.kubernetes.io/component=backend -o name | head -n 1 | xargs kubectl -n guess-game delete --wait=false

kubectl -n guess-game get pods -w
```

### Persistência

Crie um jogo, anote o `game_id` e apague o pod do banco:

```bash
kubectl -n guess-game delete pod guess-game-postgres-0
kubectl -n guess-game get pods -w
```

O pod volta com o mesmo volume, os backends são reiniciados pela livenessProbe e o jogo criado antes continua funcionando.

### NetworkPolicy

```bash
kubectl -n guess-game exec deploy/guess-game-frontend -- sh -c 'nc -z -w 3 guess-game-postgres 5432 && echo conectou || echo bloqueado'
# bloqueado
```

## Atualizar uma versão

É só trocar a tag da imagem, e o Kubernetes faz o rolling update. Para testar, publiquei a tag `1.0.1` das duas imagens (é o mesmo conteúdo da `1.0.0`).

Com Helm:

```bash
helm upgrade guess-game k8s/helm/guess-game -n guess-game --reuse-values --set backend.image.tag=1.0.1 --wait
helm upgrade guess-game k8s/helm/guess-game -n guess-game --reuse-values --set frontend.image.tag=1.0.1 --wait

helm history guess-game -n guess-game
helm rollback guess-game 1 -n guess-game --wait      # volta para a revisão 1 (a instalação)
```

Com `kubectl`:

```bash
kubectl -n guess-game set image deploy/guess-game-backend backend=docker.io/gabrielf54/guess-game-backend:1.0.1
kubectl -n guess-game rollout status deploy/guess-game-backend
kubectl -n guess-game rollout undo deploy/guess-game-backend      # volta a versão anterior
```

Para mudar a versão padrão, troque a tag no `values.yaml` e rode `sh k8s/gerar-manifests.sh`. No Postgres, trocar de 16.x para 16.y é só mudar a tag (`--set postgres.image.tag=<tag nova>`); de 16 para 17 precisaria migrar os dados com `pg_dump`/`pg_restore`.

## Observações

- O histórico do repositório original foi mantido. O código da aplicação está igual ao último commit do autor (`2c15943`).
- O `docker-compose.yml` e o `.env` da Unidade 1 continuam aqui e ainda funcionam. O README original do jogo está em [README-ORIGINAL.md](README-ORIGINAL.md).
- Um `game_id` que não existe dá erro 500 em vez de 404. É um problema da aplicação, que não alterei.

## Uso de IA

Desenvolvi este projeto com o Claude Code (Anthropic) como assistente.
