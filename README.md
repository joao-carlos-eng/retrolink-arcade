# Jogos Clássicos (Bluetooth & Rede Local)

Aplicativo mobile multiplayer moderno e acessível para crianças e adultos jogarem clássicos juntos em dois celulares via **Bluetooth** ou **Wi-Fi / Roteamento (Hotspot)** sem precisar de internet, além de modos offline **Contra o Robô** e **2 no Mesmo Celular** (com tema claro padrão e modo escuro opcional).

## Jogos Incluídos
1. **Batalha Naval** (`Turnos`) — Tabuleiro oceânico 10×10 com coordenadas A–J / 1–10, posicionamento manual ou automático e robô inteligente.
2. **Damas** (`Turnos`) — Tabuleiro clássico de madeira com captura obrigatória, captura para trás, combos em cadeia e dama voadora.
3. **Jogo da Velha** (`Turnos`) — Partidas rápidas de 3 em linha com placar de série.
4. **Ligue 4** (`Turnos`) — Tabuleiro azul clássico com fichas amarelas e vermelhas e IA Alpha-Beta.
5. **Pong** (`Tempo real`) — Partidas a 60 FPS, sincronização em tempo real e multitoque para 2 jogadores no mesmo celular.

---

## Como Jogar em Dois Celulares Android

### 1. Instalar o APK
Baixe o arquivo `Jogos-Classicos-v1.1.0-arm64.apk` (recomendado para a maioria dos celulares Android atuais) ou `Jogos-Classicos-v1.1.0-universal.apk` para os dois smartphones e habilite **"Instalar apps desconhecidos"** quando solicitado.

### 2. Via Bluetooth (Sem Internet e Sem Roteador)
1. Ligue o Bluetooth nos dois celulares e abra **Jogos Clássicos**.
2. Toque em **Via Bluetooth**.
3. No **Celular 1**: toque em **Criar Sala → Abrir Sala Bluetooth** e aceite as permissões Bluetooth + visibilidade.
4. No **Celular 2**: toque em **Entrar na Sala → Procurar Aparelhos**, aceite as permissões e toque no aparelho do Celular 1.
5. Na **Sala Conectada**, o anfitrião escolhe o jogo, ambos marcam **Pronto** e o anfitrião toca em **Começar Jogo**.

### 3. Via Wi-Fi ou Roteador do Celular (Hotspot)
1. Conectem os dois celulares no mesmo Wi-Fi **ou** ligue o **Roteador Wi-Fi (Hotspot)** em um celular e conecte o outro nele.
2. Toque em **Via Wi-Fi / Roteador**.
3. No **Celular 1**: toque em **Abrir Sala Wi-Fi**. Aparecerão o **IP**, o **Código da Sala** (`RL-XXXX-XXXX`) e o **QR Code**.
4. No **Celular 2**: toque em **Entrar na Sala → Buscar Salas** ou digite o **IP / Código da Sala**.

### 4. Jogar em Um Único Aparelho
- **Contra o Robô** / **2 no Mesmo Celular**: escolha na tela inicial e toque em qualquer jogo.
- **Simulador**: na tela **Jogar Juntos → Simulador**, teste uma sala multiplayer completa com robô amigo.

---

## Notas para iOS
O projeto inclui suporte nativo em Swift (`ios/Runner/BluetoothTransportPlugin.swift`) via `MultipeerConnectivity` (`_retrolink-arc._tcp` / `_retrolink-arc._udp`) configurado em `ios/Runner/Info.plist`. Para compilar no iOS, execute `flutter build ios` em um macOS com Xcode.
