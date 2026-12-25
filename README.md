# Pocket Go

O Pocket Go é um app para Android e iOS que abre, no celular, projetos feitos com
[NitroUI](https://nitro-ui.com) que ainda estão no seu computador. Você lê um QR Code
do terminal e o projeto aparece na tela, sem instalar um app novo para cada um.

![À esquerda, a tela inicial do Pocket Go com o botão Escanear QR. À direita, o contador de exemplo aberto, com o menu para voltar ou recarregar](docs/pocket-go-android.png)

*Capturas do app em um POCO F5 Pro com Android 15.*

## Para que serve

- Ver em um aparelho de verdade a tela que você está programando.
- Editar o código no computador e acompanhar a mudança no celular em seguida.
- Alternar entre projetos diferentes usando o mesmo app.
- Mostrar uma mudança a alguém que esteja na mesma rede.

![No Android, o starter NitroUI, o contador em 2 e o título alterado mantendo o valor 2](docs/android-fast-refresh.png)

*O título do contador foi editado no computador e o valor continuou em 2.*

## O que resolve

Normalmente, experimentar outro projeto no celular exige preparar e instalar um novo
build nativo. Quando os módulos necessários já estão no Pocket Go, basta abrir outro
QR. O projeto continua usando o NitroUI oficial e não precisa importar uma biblioteca
do Pocket Go nem publicar uma versão no Pocket OTA.

## Por que "Pocket Go"

"Pocket" é "bolso" em inglês e segue a linha do
[Pocket OTA](https://github.com/lucaswilliameufrasio/pocket-ota), o servidor de
atualizações para apps NitroUI do mesmo autor. A ideia nasceu do Expo Go, que abre projetos React Native
por QR Code. O Pocket Go não tem ligação com a Expo.

## Estado atual

Prova de conceito em Debug, sem publicação em lojas. O primeiro build do Pocket Go
ainda exige as ferramentas nativas da plataforma. Depois de instalado, o servidor
pode rodar no Linux, inclusive para desenvolver para iOS.

| Verificação | Android 15 (POCO F5 Pro) | iOS 27 (simulador) |
|---|---|---|
| Descobrir o servidor, abrir o projeto e voltar ao início | Sim | Sim |
| Editar o código e manter o estado | Sim, por Wi-Fi | Sim, com porta encaminhada |
| Abrir pela câmera do sistema | Sim, com página intermediária | Não testado |
| Ler o QR pelo leitor do Pocket Go, com ajuste de foco e brilho | Sim | Não testado (simulador sem câmera) |

Nada foi testado em um iPhone físico.

## Tela inicial

O Pocket Go em Debug abre na lista de projetos. O QR em destaque fica compacto
quando há recentes. O tema acompanha o sistema. Para conectar:

- Toque em **Escanear QR**, autorize a câmera e leia o QR `pocketgo://` do terminal.
  Se a imagem estiver clara demais, toque no QR para focar e medir a luz ali. Arraste
  para cima ou para baixo para ajustar o brilho. Um toque longo trava a área.
- Ou toque no servidor em **Na rede** (Bonjour) ou em **Recentes**.
- Ou use **Inserir endereço manual** com `IP:porta` (0.8.0) ou o link completo.

Confira o endereço antes de confirmar. Dentro do projeto, use **•••** para
recarregar ou voltar ao Pocket Go. Na tela inicial, toque em **Recentes** para
recolher a lista. O menu superior permite limpar o histórico ou o cache de bundles.

## Experimente com o Pocket Counter

O [contador de exemplo](examples/counter/src/App.tsx) é um projeto NitroUI separado.
Ele usa o SDK 0.8.0 do host e contém só o necessário para servir o app. Não tem projeto
Xcode ou Gradle próprio.

1. Instale [Bun](https://bun.sh/) 1.4.5 e `qrencode` no computador.
2. Na raiz deste repositório, rode `bun install --frozen-lockfile` e instale o
   [app de desenvolvimento](#instalar-o-pocket-go) no aparelho.
3. Ainda na raiz, execute:

   ```sh
   cd examples/counter
   bun install --frozen-lockfile
   bun ../../cli/pocket-go.mjs start
   ```

4. Com os dois dispositivos na mesma rede, toque em **Escanear QR** no Pocket Go.
   Confira o endereço e toque em **Abrir**.
5. Toque duas vezes em **Somar +1**. No arquivo `examples/counter/src/App.tsx`,
   troque `Pocket Counter` por `Meu contador` e salve. O título deve mudar e o
   valor deve continuar em **2**. Toque em **Zerar** para voltar a **0**.

## Instalar o Pocket Go

### Android

Use JDK 17, Android SDK 36, NDK 29.0.14206865, CMake 3.22.1 e `adb` no PATH.
Configure `ANDROID_HOME`. Com o emulador ou aparelho conectado, na raiz:

```sh
bun run nitro-ui android --build-only --abi x86_64
adb install -r android/app/build/outputs/apk/debug/app-debug.apk
```

Troque `x86_64` por `arm64-v8a` para aparelhos ARM64. Se o leitor não reconhecer o
link, ou para testar sem Wi-Fi, rode a CLI com `--host 127.0.0.1` e use a porta
impressa pelo terminal no lugar de `8081` nos dois comandos:

```sh
adb reverse tcp:8081 tcp:8081
adb shell am start -W -a android.intent.action.VIEW -d 'pocketgo://open/127.0.0.1/8081/0.8.0' com.example.pocketgo
```

### iOS

No Mac com Xcode 27, abra `ios/NitroUI.xcodeproj`, escolha o destino e rode em Debug.
Para iPhone físico, selecione a equipe de assinatura e um bundle ID disponível.
Permita o acesso à rede local. No simulador, abra o link impresso pela CLI com:

```sh
xcrun simctl openurl booted 'pocketgo://open/127.0.0.1/8081/0.8.0'
```

O endereço `127.0.0.1` no simulador iOS aponta para o Mac. Se o servidor estiver em
outra máquina, use o IPv4 dela na rede local.

## Usar com outro projeto

No diretório do projeto, instale as dependências dele e execute a CLI pelo caminho
da sua cópia do Pocket Go:

```sh
bun ~/projects/pocket-go/cli/pocket-go.mjs start
```

A CLI inicia `nitro-ui start`, procura uma porta livre de 8081 a 8099 e imprime
`pocketgo://open/IP/PORTA/VERSÃO`. Se houver várias interfaces, passe por exemplo
`--host 192.168.1.20`. O celular precisa conseguir acessar essa porta por HTTP e
WebSocket. Uma lista vazia no launcher é normal no Linux: o anúncio Bonjour do
servidor oficial só roda no macOS.

Para trocar de projeto, deixe o primeiro servidor aberto e rode o comando em outro
diretório. Abra o segundo link. No terminal, `r` recarrega, `m` abre o menu e `q` encerra.

## Compatibilidade e segurança

- **NitroUI 0.8.0** é a versão do host. O protocolo 0.4.0 é experimental. A CLI
  rejeita outras versões. Mudanças em módulos nativos exigem recompilar o host.
- **Use apenas computadores, projetos e redes de confiança.** O QR identifica um
  endereço e não autentica o servidor. O tráfego usa HTTP e WebSocket sem TLS.
  Projetos compartilham permissões e armazenamento do app.
- O carregamento remoto é exclusivo de Debug. Este repositório não distribui um app
  de produção nem requer o serviço Pocket OTA.

## Verificações locais

```sh
bun run typecheck
python3 tests/serve.py
cd examples/counter
bun run typecheck
```

No Mac, a partir da raiz:

```sh
swiftc ios/NitroUI/PocketLink.swift tests/LinkChecks.swift -o /tmp/check-pocket-links
/tmp/check-pocket-links
```
