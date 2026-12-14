# Divino Pastel — Fase A (pedidos sincronizados via Supabase)

Site estático: `index.html` + `config.js`. Não precisa de build nem de `npm install`.

## O que sincroniza e o que não
- **Sincroniza (Supabase):** pedidos, itens, valores, contato, status e histórico de status. Balcão e cozinha enxergam os mesmos pedidos em segundos.
- **Fica local em cada aparelho:** cardápio, preços, ingredientes e quantidades, clientes, promoções, configurações e a lista de operadores. Por enquanto, configure isso no aparelho do balcão.

## Publicar na Vercel
1. Crie um repositório novo no GitHub só para este projeto (não use o do Nosso Baba) e suba os arquivos `index.html` e `config.js` (Add file → Upload files).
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
