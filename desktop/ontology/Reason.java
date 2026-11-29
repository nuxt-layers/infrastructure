import org.apache.jena.rdf.model.*;
import org.apache.jena.reasoner.ReasonerRegistry;
import org.apache.jena.shacl.*;
import java.nio.file.*;
import java.io.*;

class Reason {
    static Model read(String path) throws IOException {
        Model m = ModelFactory.createDefaultModel();
        try (InputStream in = Files.newInputStream(Path.of(path))) {
            m.read(in, "https://local.invalid/", "TURTLE");
            return m;
        } catch (Exception e) { m.close(); throw e; }
    }
    public static void main(String[] args) throws Exception {
        try (var schema = new CloseModel(read("/input/schema.ttl"));
             var data = new CloseModel(read("/input/data.ttl"));
             var shapes = new CloseModel(read("/input/shapes.ttl"))) {
            var inferred = ModelFactory.createInfModel(ReasonerRegistry.getOWLMicroReasoner(), schema.model, data.model);
            try {
                var result = ShaclValidator.get().validate(Shapes.parse(shapes.model.getGraph()), inferred.getGraph());
                result.getModel().write(System.out, "TURTLE");
                if (!result.conforms()) System.exit(2);
            } finally { inferred.close(); }
        }
    }
    record CloseModel(Model model) implements AutoCloseable {
        public void close() { model.close(); }
    }
}
