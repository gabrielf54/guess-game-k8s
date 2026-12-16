-- mesma tabela que a aplicação cria; aqui ela já existe antes dos backends subirem
CREATE TABLE IF NOT EXISTS game (
    game_id TEXT PRIMARY KEY,
    password TEXT,
    attempts INTEGER
);
