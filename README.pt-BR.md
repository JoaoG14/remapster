# Remapster

[English](README.md) · **Português (Brasil)**

Troque a função das teclas do Mac. Use o Caps Lock como Esc, inverta Command e Option em um teclado de PC ou segure uma tecla para mover o cursor sem tirar a mão das letras. O Remapster fica na barra de menus, dispensa a instalação de drivers e restaura a configuração de cada teclado quando você encerra o app.

## Como executar

Você precisa do macOS 14 ou posterior e do Xcode com as ferramentas de linha de comando.

```sh
./Scripts/build-app.sh
open .build/Remapster.app
```

Na primeira vez que você abre o app, pode ativar ou desativar duas configurações independentes.

- **Swap Command and Option** inverte as teclas Command e Option em teclados de PC.
- **Caps Lock layer** ativa uma segunda função para outras teclas enquanto você segura o Caps Lock.

Se você ativar a camada do Caps Lock, o app pede permissão de **Acessibilidade** e oferece uma frase para testar os atalhos. Use **⌘W** para fechar a janela. Para suspender todas as alterações temporariamente, escolha **Pause Remapster** na barra de menus.

## Como remapear teclas

Clique em **Add**. Em **When you press**, grave a tecla ou o atalho de origem. Em **Send**, grave o que o Mac deve receber. Segure as teclas modificadoras enquanto pressiona a tecla principal ou escolha os modificadores em **Choose → Held modifiers**. Para remapear um modificador, pressione e solte a tecla sozinha. Para inverter duas teclas, marque **Swap both ways**.

Em **Also allow**, escolha quais modificadores extras podem acompanhar o atalho de saída. Os modificadores exigidos pela regra não são repassados. Quando várias regras se aplicam, o Remapster escolhe a que exige mais teclas, contando a tecla de camada. Em caso de empate, têm preferência a regra da camada, depois a que aceita menos modificadores extras e, por fim, a que aparece primeiro na lista.

O remapeamento de teclas individuais dispensa permissões. Os atalhos e a camada precisam de acesso à Acessibilidade.

## Camada do Caps Lock

Segure o Caps Lock e pressione uma das teclas abaixo para usar os atalhos padrão.

| Caps Lock + | Resultado |
| --- | --- |
| J | ↑ Para cima |
| M | ↓ Para baixo |
| K | ← Para a esquerda |
| L | → Para a direita |
| H | Return |
| ; | Delete |

Acrescente **Shift** para selecionar texto ou **Command** para ir ao início ou ao fim da linha. Para navegar ou apagar uma palavra por vez, segure também o **Control esquerdo** e pressione K, L ou ponto e vírgula. Esses atalhos enviam **Option esquerdo** com a seta correspondente ou Delete e também aceitam Shift. Se você segurar Command ou Option, vale a regra normal da camada.

Clique em qualquer linha para editá-la. Em **Settings**, a opção **Hold Control to move by word** adiciona ou remove os três atalhos por palavra. Você também pode usar o Command direito ou o Option direito como tecla de camada.

## Como funciona

1. **Teclas individuais.** O Remapster usa o mesmo mecanismo de mapeamento por teclado dos Ajustes do Sistema do macOS. A alteração ocorre antes que os apps recebam a tecla. Cada teclado mantém suas configurações de modificadores, e os teclados conectados depois também recebem os remapeamentos. Ao pausar ou encerrar o Remapster, cada teclado volta à configuração anterior. O macOS também limpa o mapeamento ao reiniciar.
2. **Camada e atalhos.** O mesmo mecanismo associa o Caps Lock ao Control direito. Um filtro de eventos (`event tap`) processa a camada e os atalhos globais. Se uma tecla também iniciar um atalho, o filtro trata o remapeamento individual enquanto a permissão de Acessibilidade estiver ativa. Assim, a regra mais específica pode ter prioridade.

Antes de usar o Remapster, encerre o Karabiner-Elements ou desative as regras que afetam as mesmas teclas para evitar remapeamentos em duplicidade. O Remapster avisa se o Karabiner estiver em execução. Nos campos de senha, a camada fica suspensa enquanto a Entrada Segura do macOS estiver ativa.

<details>
<summary>Desenvolvimento</summary>

Execute os testes com `swift test`. O comando `REMAPSTER_E2E=1 swift test` inclui dois testes que interagem com o sistema.

- O primeiro envia eventos reais de teclado pelo servidor de janelas. Um filtro intercepta as teclas de teste antes que cheguem a outros apps.
- O segundo aplica remapeamentos aos teclados conectados e depois restaura as configurações anteriores.

Esses testes exigem permissão de Acessibilidade para o app que os executa.

Para manter a permissão de Acessibilidade entre compilações, use sempre a mesma identidade de assinatura.

```sh
git config --local remapster.signingIdentity "Apple Development: Your Name (ID)"
```

</details>

[Licença MIT](LICENSE)
