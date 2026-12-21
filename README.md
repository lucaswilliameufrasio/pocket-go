# Pocket Go — prova de conceito iOS

Cliente **Debug** para abrir um projeto NitroUI na rede local pela Câmera do iPhone.
O app testado não precisa importar o Pocket Go. O servidor, o cliente de Fast Refresh,
o menu de desenvolvimento e o renderer são do NitroUI. Não há publicação no Pocket OTA.

## Instalar o host uma vez

No Mac com Xcode 27, na pasta `PocketGo`, rode `bun install --frozen-lockfile`.
Abra `ios/NitroUI.xcodeproj`, escolha o destino e rode em Debug. Em iPhone físico,
selecione sua equipe de assinatura e um bundle ID disponível. Permita acesso à rede local.
O app abre a lista de servidores do SDK. No Linux, use o QR mesmo que a lista esteja vazia:
o servidor oficial só anuncia via Bonjour no macOS.

## Abrir um projeto

Com Bun 1.4.5 e `qrencode` no PATH, entre no diretório do projeto que quer visualizar.
Instale as dependências dele, depois rode, ajustando o caminho:

```sh
bun ~/projects/PocketGo/cli/pocket-go.mjs start
```

Se a máquina tiver várias interfaces, passe `--host 192.168.1.20` com o IPv4 da máquina
na rede do iPhone. Confira se a porta impressa está acessível na mesma rede.
Leia o QR pela Câmera, toque no link e confirme o endereço no Pocket Go.
Edite um texto de `src/App.tsx` e salve. Para trocar de projeto, inicie outro servidor
e abra o novo QR. O próprio `PocketGo/src` é um segundo exemplo NitroUI 0.6.1.

Use apenas projetos e redes de confiança: o tráfego é HTTP local, o link não autentica
o servidor e os projetos compartilham o armazenamento e permissões do host.
O host inclui os módulos do starter 0.6.1. Um módulo nativo extra exige outro build.
O protocolo do Racha 0.4.0 é experimental: receber JS não comprova compatibilidade nativa.
Release e Android ainda usam o starter oficial.

## Verificar no Mac

```sh
swiftc ios/NitroUI/PocketLink.swift tests/LinkChecks.swift -o /tmp/check-pocket-links
/tmp/check-pocket-links
bun run nitro-ui ios --device <UDID>
xcrun simctl openurl booted 'pocketgo://open/192.168.1.20/8081/0.6.1'
```

Substitua o exemplo pelo link emitido para o projeto. Confira abertura a frio e com o app
já aberto, cancelamento, edição mantendo estado, `r` para recarregar e troca de projeto
sem sobreposição de janelas. Desligue o servidor para testar a recuperação.
