# RetroLink Arcade

Plataforma mobile multiplayer estilo **Arcade CRT Neon** em Flutter (Android & iOS), projetada para conectar dois celulares via **Bluetooth P2P** ou **Rede Local (Wi-Fi / Roteador / Hotspot)** sem precisar de internet, além de modos offline **Treino VS CPU** e **2P Mesmo Aparelho**.

## Jogos Incluídos
1. **Batalha Naval** (`TURNOS`) — Grade 10×10, posicionamento manual/automático, radar com névoa de guerra e IA caçadora.
2. **Damas Clássico** (`TURNOS`) — Regras brasileiras (captura obrigatória, captura para trás, combos em cadeia e Dama voadora) + IA Alpha-Beta.
3. **Jogo da Velha** (`TURNOS`) — Tabuleiro 3×3 neon com placar de série e IA Minimax.
4. **Ligue 4** (`TURNOS`) — Grade 7×6 com gravidade, destaque de sequência vencedora e IA Alpha-Beta.
5. **Pong Retrô** (`TEMPO REAL`) — Física a 60 FPS, sincronização Host→Cliente a 30 Hz e suporte multitoque para 2 jogadores na mesma tela.

---

## Como Jogar em Dois Celulares Android

### 1. Instalar o APK
Compile ou transfira o arquivo `build/app/outputs/flutter-apk/app-release.apk` para os dois smartphones Android e instale-o (habilitando a instalação de fontes desconhecidas quando solicitado).

### 2. Via Bluetooth P2P (Sem Internet e Sem Roteador)
1. Ligue o Bluetooth nos dois aparelhos e abra o **RetroLink Arcade**.
2. Toque em **BLUETOOTH P2P**.
3. No **Celular 1 (Host)**: toque em **CRIAR SALA → ABRIR SALA BLUETOOTH** e aceite as permissões Bluetooth + visibilidade.
4. No **Celular 2 (Convidado)**: toque em **ENTRAR EM SALA → PROCURAR APARELHOS BLUETOOTH**, aceite as permissões e toque no aparelho do Celular 1.
5. Na **Sala Conectada**, o Host escolhe o cartucho do jogo, ambos marcam **PRONTO** e o Host toca em **INICIAR PARTIDA**.

### 3. Via Rede Local / Roteamento (Wi-Fi ou Hotspot do Celular)
1. Conecte os dois aparelhos na mesma rede Wi-Fi **ou** ative o **Roteador Wi-Fi (Hotspot)** no Celular 1 e conecte o Celular 2 nele.
2. Toque em **WI-FI / HOTSPOT**.
3. No **Celular 1 (Host)**: toque em **ABRIR SALA WI-FI / HOTSPOT**. Será exibido o **IP**, o **Código da Sala** (`RL-XXXX-XXXX`) e o **QR Code**.
4. No **Celular 2 (Convidado)**: toque em **ENTRAR EM SALA → BUSCAR SALAS** (descoberta automática via UDP `45454`) ou digite diretamente o **IP / Código da Sala** (TCP `45455`).

### 4. Testar em Um Único Aparelho
- **Simulador P2P**: na tela de Lobby, acesse a aba **SIMULADOR P2P → CONECTAR PAR SIMULADO** para testar o fluxo completo de handshake, ping, chat de emotes e partida contra um bot remoto simulado em loopback.
- **Treino VS CPU** / **2P Mesmo Aparelho**: selecione o modo desejado na tela inicial e toque diretamente em qualquer cartucho.

---

## Notas para iOS
O projeto inclui a implementação nativa em Swift (`ios/Runner/BluetoothTransportPlugin.swift`) usando `MultipeerConnectivity` (`_retrolink-arc._tcp` / `_retrolink-arc._udp`) e permissões configuradas em `ios/Runner/Info.plist`. Para gerar o app iOS, execute `flutter build ios` em um macOS com Xcode instalado.
