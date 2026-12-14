ecr := '651993838439.dkr.ecr.us-east-1.amazonaws.com'
nfregistry := 'csartifacts.pfizer.com'

name := 'bichkd/falco'
image := ecr + '/' + name
platform := 'linux/amd64'
version := `awk '/^  VERSION [0-9.]+$/ {print $NF}' ../CMakeLists.txt` + '-pfizer'

default:
  @{{just_executable()}} -f {{justfile()}} --list

# context is the repo root; docker/Dockerfile.dockerignore applies
build:
  docker build --progress=plain --platform {{platform}} -f Dockerfile -t "{{image}}:{{version}}" -t "{{image}}:latest" ..

push: build auth
  docker push "{{image}}:{{version}}"
  docker push "{{image}}:latest"

auth:
  aws ecr get-login-password --region us-east-1 | docker login --username AWS --password-stdin "{{ecr}}"

# stage: prod | test -> csartifacts repo nextflow-<stage>
publish tag=version stage='prod': auth
  oras cp "{{image}}:{{tag}}" "{{nfregistry}}/nextflow-{{stage}}/{{name}}:{{tag}}"
