# Metragem

App de iPhone que escaneia um imóvel com o LiDAR e gera a planta, com a estrutura separada dos móveis. Os dados ficam só no aparelho.

**Situação:** a versão 0.1 funcionou no iPhone. A versão 0.2 (este código) ainda não foi compilada nem testada no aparelho.

O projeto nasceu com o nome MapHome, que continua na pasta, no repositório e na identificação interna do app. Não mude a identificação (`com.maphome.app`): é ela que faz a atualização entrar por cima sem apagar os dados.

## O que o app faz

- Escaneia cômodo a cômodo e junta tudo em uma planta.
- Mostra paredes, portas, janelas e vãos, com comprimento das paredes, área e pé-direito.
- Liga e desliga, em separado, os móveis e eletrodomésticos e as louças, escada e lareira.
- Mostra a planta em 2D e em 3D, com ou sem móveis.
- Deixa corrigir medidas: o cômodo, a área, a planta e o 3D se ajustam, e dá para voltar ao que o LiDAR mediu.
- Guarda fotos, vídeos e notas do imóvel e de cada cômodo.
- **Planejar:** em uma cópia da planta, testa móveis, retira e cria paredes, e compara com o atual.
- Exporta PDF, imagem e modelo 3D.
- Tema claro, escuro ou automático.

## Limites

- **Não identifica parede estrutural.** O app separa paredes de móveis, mas não sabe quais paredes sustentam o prédio. Confirme na planta original ou com um engenheiro.
- As medidas são aproximadas. A área é a interna de cada cômodo escaneado e não equivale à área privativa da matrícula.
- Corrigir uma medida ajusta o desenho dos cômodos vizinhos. Parede inclinada muda só o número.
- Paredes curvas aparecem como linha reta.
- Armário embutido é tratado como móvel.
- Se o app sair da tela no meio da visita, ele perde a posição: dá para finalizar com o que já foi feito, mas não acrescentar cômodos.

## Como colocar no iPhone sem ter um Mac

Nada é enviado sozinho. A compilação só roda quando você clica no botão.

1. Coloque esta pasta em um repositório na conta do GitHub que você escolher.
2. No GitHub: **Actions › Compilar app › Run workflow**. No fim, baixe `Metragem-ipa` e descompacte.
3. No PC, instale o [Sideloadly](https://sideloadly.io) e as versões do iTunes e do iCloud do site da Apple. A versão do iTunes da Microsoft Store causa erros.
4. Ligue o iPhone pelo cabo e toque em **Confiar**.
5. Abra `Metragem.ipa` no Sideloadly, informe um Apple ID (de preferência um secundário) e instale.
6. No iPhone, ative **Ajustes › Privacidade e Segurança › Modo de Desenvolvedor**. Se o iPhone pedir, confie no seu Apple ID em **Ajustes › Geral › VPN e Gerenciamento de Dispositivo**.

Com Apple ID gratuito o app funciona por 7 dias. Depois, instale de novo por cima, com o mesmo Apple ID e sem apagar o app, para manter os seus espaços.

## Como escanear

- Acenda as luzes e abra as cortinas e as portas internas.
- Ande devagar e aponte para o encontro das paredes com o chão e com o teto.
- Conclua um cômodo por vez e siga para o próximo sem bloquear o celular.

## Arquivos

| Arquivo | Função |
|---|---|
| `project.yml` | Configuração que gera o projeto do Xcode |
| `MapHome/ScanController.swift`, `ScanView.swift` | Escaneamento |
| `MapHome/Models.swift`, `Geometry.swift`, `Corrections.swift` | Dados, contas da planta e medidas corrigidas |
| `MapHome/PlanBuilder.swift` | Converte o 3D do RoomPlan na planta 2D |
| `MapHome/HomeView.swift`, `SettingsView.swift` | Meus espaços e Configurações |
| `MapHome/VisitDetailView.swift`, `DataView.swift`, `MeasureSheet.swift` | Planta, dados e medidas |
| `MapHome/PlanCanvas.swift`, `PlanStage.swift`, `PlanModelView.swift` | Desenho da planta, toques e 3D |
| `MapHome/Planner.swift`, `PlannerView.swift` | Planejamento |
| `MapHome/MediaViews.swift` | Fotos e vídeos |
| `MapHome/PlanExporter.swift` | PDF e imagem |
| `MapHome/VisitStore.swift` | Gravação no aparelho |
| `verificacao/` | Testes das contas, rodados junto com a compilação |
| `.github/workflows/build.yml` | Receita de compilação, só por clique |
