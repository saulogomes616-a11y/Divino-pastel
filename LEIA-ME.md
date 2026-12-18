# Divino Pastel — Fase A (pedidos sincronizados via Supabase)

Site estático: `index.html`, `config.js`, `logo.webp`, `favicon.png`, `manifest.webmanifest`, `sw.js`, `icon-192.png`, `icon-512.png` e `icon-maskable-512.png` (todos na raiz do repositório). Não precisa de build nem de `npm install`.

## O que sincroniza e o que não
- **Sincroniza (Supabase):** pedidos, itens, valores, contato, status e histórico de status. Balcão e cozinha enxergam os mesmos pedidos em segundos.
- **Fica local em cada aparelho:** cardápio, preços, ingredientes e quantidades, clientes, promoções, configurações e a lista de operadores. Por enquanto, configure isso no aparelho do balcão.

## Publicar na Vercel
1. Crie um repositório novo no GitHub só para este projeto (não use o do Nosso Baba) e suba todos os arquivos listados acima (Add file → Upload files).
2. Na Vercel: Add New → Project → importe o repositório. Framework: **Other**. Não há comando de build nem pasta de saída especial. Clique em Deploy.
3. Abra a URL em dois aparelhos e entre com contas diferentes.

## Contas
Uma conta por função, criadas em Authentication → Users no Supabase e vinculadas na tabela `profiles` (feito para as 3 contas de teste): administrador, balcão (atendente) e cozinha. O nome de quem está operando é só um registro.

## Roteiro de teste (dois aparelhos)
1. Balcão: criar pedido do João, Pix, retirada, e confirmar. A tela mostra "Enviando…" e depois o número do pedido.
2. Cozinha: o pedido aparece em Novos em poucos segundos, sem atualizar a página.
3. Cozinha: iniciar preparo, depois marcar como pronto. No balcão, o pedido muda de coluna.
4. Balcão: concluir. Conferir o histórico (com quem operou cada etapa).
5. Cancelar outro pedido com motivo. Cozinha não deve ver o botão de concluir nem valores.
6. Desligar o Wi-Fi do balcão e tentar confirmar: deve aparecer "O pedido NÃO foi enviado" e os itens voltam ao carrinho.

## Limitações conhecidas (Fase A)
- Nada disso foi testado contra o banco real por mim. Esse roteiro é o primeiro teste.
- Ao cancelar um pedido, a quantidade em estoque do produto não é devolvida (só funciona no modo local).
- Pedidos criados em modo local antes do login não são enviados ao Supabase.
- Sem fila offline: sem internet não é possível criar pedidos nem mudar status. Se o sistema cair, volte ao papel.
- Os relatórios e o histórico usam os últimos 90 dias de pedidos.

## Instalar no tablet Android (PWA)
1. No tablet, abra o endereço do sistema no **Chrome** e faça login uma vez.
2. Toque nos três pontinhos (⋮) → **Instalar app** (ou **Adicionar à tela inicial**) → confirme.
3. O ícone **Divino Pastel** aparece na tela inicial. Ao tocar, o sistema abre sem a barra do Chrome.
4. Se a opção não aparecer, atualize a página e confira se o site está em https (a Vercel já entrega assim).

Sem internet o app mostra "Sem conexão com a internet" e orienta voltar ao papel. Ele **não guarda pedidos no aparelho** e não envia nada offline.
Depois de publicar uma versão nova, feche e abra o app instalado (ou puxe para atualizar) para carregar a versão mais recente.

## O que está sincronizado e o que ainda é local
- **No Supabase:** pedidos, itens, valores, contato, status, pagamento e histórico.
- **Ainda só em cada aparelho (localStorage):** clientes, cardápio/preços/estoque, ingredientes, promoções, configurações e a lista de operadores. A migração desses dados é a próxima etapa.

## Expediente e arquivamento (versão atual)
- **Expediente:** o administrador ou o balcão abre e encerra manualmente, em *Expediente*. Sem expediente aberto o banco recusa novos pedidos. Ao encerrar, o resumo (pedidos, concluídos, cancelados, vendido, recebido, pendente, ticket médio e valores por forma de pagamento) fica guardado.
- **Arquivar pedido:** só o administrador, em Histórico → abrir o pedido → *Arquivar pedido…* (exige motivo e confirmação). O pedido sai do histórico normal, dos relatórios e do resumo do expediente, mas continua no banco e pode ser restaurado em *Mostrar pedidos arquivados*. Pedidos em andamento não podem ser arquivados.
- A API não permite mais apagar pedidos: só criar e atualizar. Mudanças de arquivamento ficam no histórico do pedido.
