#!/bin/sh
# gera os YAML puros a partir do chart (rodar de novo quando mudar o chart)
set -e
cd "$(dirname "$0")"
{
  echo "# GERADO por k8s/gerar-manifests.sh a partir de k8s/helm/guess-game. Não edite à mão."
  helm template guess-game helm/guess-game --namespace guess-game
} > manifests/guess-game.yaml
echo "manifests/guess-game.yaml atualizado"
