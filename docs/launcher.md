# Início do Pocket Go

Escolha: [lista da A](prototypes/lista.png) com [destaque da B](prototypes/qr.png),
tema automático e instrução sobre Wi-Fi. O QR é central quando não há histórico
e compacto com recentes, que podem ser recolhidos. O menu do projeto retorna ao início.

Referências consultadas em 22/12/2026. O objetivo é permitir abrir um projeto
deliberadamente e voltar à lista sem que um exemplo em cache pareça ser o host.

- [Expo Go](https://apps.apple.com/gb/app/expo-go/id982107779): o estado vazio mostra o comando acima da lista. Adaptar para a CLI local, sem exigir conta nem apresentar um projeto fictício.
- [Expo Dev Client](https://docs.expo.dev/static/images/dev-client/launcher-screen-simulator.webp): cada servidor ocupa duas linhas (nome e endereço); a entrada manual fica junto da lista. Distinguir disponibilidade de histórico sem depender só de cor. Dispensar as abas de atualizações e de conta.
- [LocalSend](https://localsend.org/img/hero-mobile.webp): uma ação central e histórico no topo deixam clara a tarefa principal. O mesmo espaço pode destacar a leitura do QR; em contrapartida, cabem menos projetos à vista.

Direções para comparar: lista primeiro, com QR acima dos recentes e endereços sempre visíveis; ou QR primeiro, com área de leitura em destaque e histórico secundário. Em ambas, a câmera só deve abrir por ação do usuário. Testar primeiro uso, permissão negada, link inválido, servidor indisponível, volta ao início e reabertura com cache.
