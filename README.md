# Pocket Go

Abra projetos [NitroUI](https://nitro-ui.com) no Android ou iOS pelo QR Code do terminal.
Edite o TSX no computador e acompanhe a mudança no celular com o Fast Refresh.

## O que é e para que serve

O Pocket Go é um app de desenvolvimento e uma CLI local. Você instala o app uma vez
e usa o mesmo binário para experimentar diferentes projetos compatíveis. Serve para
prototipar uma tela, testar uma interação no aparelho ou mostrar uma mudança a alguém
na mesma rede.

Normalmente, experimentar outro projeto no celular exige preparar e instalar um novo
build nativo. Quando os módulos necessários já estão no Pocket Go, basta abrir outro
QR. O projeto continua usando o NitroUI oficial e não precisa importar uma biblioteca
do Pocket Go. Também não precisa publicar uma versão no Pocket OTA.

**Estado atual:** prova de conceito em Debug. O primeiro build do Pocket Go ainda
exige as ferramentas nativas da plataforma. Depois de instalado, o servidor pode rodar
no Linux, inclusive para desenvolver para iOS.

![No Android, o starter NitroUI, o contador em 2 e o título alterado mantendo o valor 2](docs/android-fast-refresh.png)

No emulador Android 15, abrimos o starter, trocamos para o contador e editamos o
título no Linux. O número permaneceu em 2 e o processo do app continuou o mesmo.
No simulador iOS 27, repetimos a troca com o Racha de Digitação e preservamos a
frase da corrida. Os testes usaram links abertos por ADB e `simctl` com portas
encaminhadas. A leitura pela câmera e a conexão Wi-Fi em aparelho físico ainda
precisam de validação no iPhone. No POCO F5 Pro (Android 15), validamos o Wi-Fi
direto com o Mac, a câmera do sistema via página intermediária, a descoberta
do servidor e o retorno pelo menu. A leitura pelo scanner interno ainda precisa
de teste com a câmera física.

## Tela inicial

O Pocket Go em Debug abre na lista de projetos. O QR em destaque fica compacto
quando há recentes. O tema acompanha o sistema. Para conectar:

- Toque em **Escanear QR**, autorize a câmera e leia o QR `pocketgo://` do terminal.
- Ou toque no servidor em **Na rede** (Bonjour) ou em **Recentes**.
- Ou use **Inserir endereço manual** com `IP:porta` (0.6.1) ou o link completo.

Confira o endereço antes de confirmar. Dentro do projeto, use **•••** para
recarregar ou voltar ao Pocket Go. Na tela inicial, toque em **Recentes** para
recolher a lista. O menu superior permite limpar o histórico ou o cache de bundles.

## Experimente com o Pocket Counter

O [contador de exemplo](examples/counter/src/App.tsx) é um projeto NitroUI separado.
Ele usa o SDK 0.6.1 do host e contém só o necessário para servir o app. Não tem projeto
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
adb shell am start -W -a android.intent.action.VIEW -d 'pocketgo://open/127.0.0.1/8081/0.6.1' com.example.pocketgo
```

### iOS

No Mac com Xcode 27, abra `ios/NitroUI.xcodeproj`, escolha o destino e rode em Debug.
Para iPhone físico, selecione a equipe de assinatura e um bundle ID disponível.
Permita o acesso à rede local. No simulador, abra o link impresso pela CLI com:

```sh
xcrun simctl openurl booted 'pocketgo://open/127.0.0.1/8081/0.6.1'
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

- **NitroUI 0.6.1** é a versão do host. O protocolo 0.4.0 é experimental. A CLI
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
