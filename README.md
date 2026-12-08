# LaunchGrid

Um launcher de apps para macOS no estilo do antigo Launchpad: grade paginada em tela cheia (ou em janela), busca instantânea, pastas, ordenação personalizada e atalhos globais. Escrito em Swift puro (AppKit + SwiftUI), sem dependências externas e sem rede.

> **Projeto independente.** O LaunchGrid foi feito por inspiração no [LaunchOS](https://launchosapp.com) e não tem nenhuma ligação com a Remix Design Studio. Nenhum código, asset ou texto do LaunchOS foi copiado; o que existe aqui foi escrito do zero a partir do comportamento observado. "LaunchOS" é marca de seus respectivos donos.

## O que dá para fazer

| Área | Recurso |
|---|---|
| **Abrir** | Atalho global configurável, tecla F4 / botão do Launchpad (Touch Bar), hot corner em qualquer canto (com tecla modificadora opcional) e pinça no trackpad (3, 4 ou 5 dedos) |
| **Navegar** | Páginas com arraste e inércia, setas do teclado, bolinhas de página (dá para deslizar sobre elas), busca digitando direto |
| **Organizar** | Ordenação por nome, data de adição, última abertura, frequência de uso ou **Personalizada** com arrastar e soltar |
| **Pastas** | Criar pasta pelo menu, arrastar um app para dentro, renomear, tirar da pasta, desfazer |
| **Seleção em lote** | ⌘+clique em vários apps → nova pasta, mover para pasta ou ocultar de uma vez |
| **Layout** | Importar o layout do Launchpad do sistema, exportar/importar backup (`.lgbackup`), organizar em pastas por categoria |
| **Apps** | Ocultar/mostrar, mostrar no Finder, desinstalar (com lista dos arquivos associados, vai para o Lixo) |
| **Aparência** | Tela cheia ou janela, fundo escuro, imagem do wallpaper desfocada ou vidro, grade configurável, ocultar nomes, escolher em qual tela abrir, ícone na barra de menus e/ou no Dock |

## Requisitos

- macOS 13 ou mais novo
- Xcode Command Line Tools (`xcode-select --install`) para compilar

## Instalar

```bash
git clone <url-do-repositorio> launchgrid
cd launchgrid
./build.sh --install
```

O `build.sh` compila com `swiftc`, monta o `LaunchGrid.app`, assina e (com `--install`) copia para `/Applications` e abre. Sem `--install`, o app fica em `build/LaunchGrid.app`.

Sobre a assinatura: o macOS associa as permissões (Acessibilidade, Full Disk Access) à assinatura do app. Sem certificado, o `build.sh` assina de forma ad hoc e **você precisará conceder as permissões de novo a cada build**. Para mantê-las, crie um certificado autoassinado de code signing no Keychain Access e informe o nome dele em `LG_SIGN_IDENTITY` (variável de ambiente ou um arquivo `.build.local` na raiz, que o git ignora):

```bash
echo 'LG_SIGN_IDENTITY="Meu Certificado Local"' > .build.local
```

Use `LG_ADHOC=1 ./build.sh` para forçar a assinatura ad hoc. O bundle id padrão é `com.matheus.launchgrid`; troque no `build.sh` se for distribuir sua própria build.

## Permissões

O LaunchGrid só pede o que cada recurso precisa, e funciona sem nenhuma delas (com menos recursos):

| Permissão | Para quê | Sem ela |
|---|---|---|
| **Acessibilidade** | Atalho global, F4 e pinça no trackpad | Esses gatilhos não funcionam; o resto sim |
| **Full Disk Access** | Ordenar por **frequência de uso** (lê o histórico de uso do macOS) | Cai para o contador do Spotlight |
| **Automação** (Finder) | — | Não é usada |

Tudo roda localmente. Nada é enviado para a internet.

## Como usar

- **Abrir/fechar:** atalho configurado nos Ajustes, F4, hot corner ou pinça. `Esc` fecha. Clicar numa área vazia também fecha (configurável).
- **Menu principal:** botão ao lado da busca → Ajustes, Ordenar Por, Modo de exibição, Sensibilidade da rolagem, Layout (importar/exportar/organizar).
- **Reordenar:** escolha *Ordenar Por → Personalizada* e arraste os ícones.
- **Pastas:** clique direito num app → *Nova pasta com este app*; ou arraste um app sobre uma pasta.
- **Vários de uma vez:** ⌘+clique para selecionar, depois clique direito.
- **Desinstalar:** clique direito → *Desinstalar…* mostra tudo o que será movido para o Lixo e pede confirmação. Apps do sistema não podem ser desinstalados.

## Onde ficam os dados

| O quê | Onde |
|---|---|
| Layout (ordem, pastas, apelidos) | `~/Library/Application Support/LaunchGrid/layout.json` |
| Preferências | `UserDefaults` (`com.matheus.launchgrid`) |

O arquivo de layout é JSON versionado e identifica os apps pelo **bundle id**, então mover um app de pasta não perde a posição dele.

## Como o código funciona

São ~1.800 linhas em `Sources/`, sem pacotes de terceiros.

```
Sources/
├── main.swift            Ponto de entrada (app em modo "accessory", sem ícone no Dock por padrão)
├── AppDelegate.swift     Janela overlay por tela, atalho/F4 (event tap), rolagem por gesto, barra de menus
├── AppStore.swift        Varre as pastas de apps; lê nome, ícone, categoria e datas (Spotlight)
├── LauncherView.swift    Modelo (ordenação, pastas, seleção) e as views SwiftUI (grade, células, pasta aberta)
├── LayoutStore.swift     Persistência do layout em JSON, por bundle id; operações de pasta
├── LayoutTransfer.swift  Importar do Launchpad do sistema, backup/restauração, organizar por categoria
├── UsageStats.swift      Tempo de uso por app (SQLite, somente leitura)
├── Triggers.swift        Hot corner (timer) e pinça (event tap só de escuta)
├── Uninstaller.swift     Localiza arquivos associados e move para o Lixo
├── Settings.swift        Preferências (UserDefaults) e fundo/wallpaper
└── SettingsView.swift    Janela de Ajustes
```

Pontos de design que valem conhecer:

- **Modelo de ordenação.** `LauncherModel.reorder()` calcula a lista do nível superior (apps fora de pasta + pastas) e uma lista plana para a busca. Na ordem Personalizada, as pastas entram na ordem como `folder:<id>`. Em outras ordenações, as pastas vêm primeiro.
- **Pastas.** Uma pasta é um `AppItem` com `isFolder = true` e `children`. O ícone é desenhado com um `NSImage` (grade 3×3 dos ícones internos), então a grade trata app e pasta do mesmo jeito.
- **Frequência de uso.** `UsageStats` abre o banco de uso do macOS em modo somente leitura e soma o tempo por bundle id nos últimos 30 dias. Se o acesso for negado, o app usa o contador do Spotlight e segue funcionando.
- **Importar do Launchpad.** `LaunchpadImport` lê o SQLite do Dock (`items`, `apps`, `groups`): raiz → páginas → apps ou grupos, e converte para ordem + pastas. Roda só em leitura.
- **Gatilhos.** F4 e o atalho usam um event tap ativo (para poder consumir a tecla). A pinça usa um tap só de escuta e conta os dedos. O hot corner é um timer de 0,1 s sobre a posição do mouse, e ignora cantos "internos" entre duas telas.
- **Desempenho.** Ícones são carregados fora da thread principal durante a varredura, e a grade só renderiza a página atual e as vizinhas.

### Variáveis de ambiente (depuração)

| Variável | Efeito |
|---|---|
| `LG_DEBUG=1` | Logs de teclas/gestos |
| `LG_LAYOUT_PATH=/caminho/layout.json` | Usa outro arquivo de layout (útil em testes) |
| `LG_ADHOC=1` | Usado no `build.sh` para assinar de forma ad hoc |
| `LG_SIGN_IDENTITY` | Certificado de code signing usado pelo `build.sh` |

Argumento de linha de comando: `--show` abre o launcher assim que o app inicia.

## Limitações conhecidas

- O app não é notarizado; ao rodar em outra máquina o macOS pode pedir para liberar em *Ajustes do Sistema → Privacidade e Segurança*.
- Os gestos de pinça e o hot corner podem conflitar com os do sistema; desative o equivalente nos Ajustes do macOS se necessário.
- A pinça depende da Acessibilidade e não foi testada em todos os modelos de trackpad.

## Contribuir

Issues e pull requests são bem-vindos. O projeto não tem dependências: `./build.sh` basta para compilar. Antes de abrir um PR, rode `swiftc -typecheck Sources/*.swift` e teste na interface (pastas, arraste, hot corner).

## Licença

MIT — veja [LICENSE](LICENSE).
