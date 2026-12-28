import '../models/app_user.dart';
import '../models/master_models.dart';
import '../models/product.dart';

class SeedData {
  static List<AppUser> initialUsers(String timestamp) => [
        AppUser(
          username: 'admin',
          fullName: 'Super Administrador',
          role: UserRole.superAdmin,
          pinHash: AppUser.hashPin('admin', '1234'),
          isActive: true,
          createdBy: 'sistema',
          createdAt: timestamp,
          updatedAt: timestamp,
        ),
        AppUser(
          username: 'jefe',
          fullName: 'Jefe de Almacén',
          role: UserRole.warehouseManager,
          pinHash: AppUser.hashPin('jefe', '1234'),
          isActive: true,
          createdBy: 'sistema',
          createdAt: timestamp,
          updatedAt: timestamp,
        ),
        AppUser(
          username: 'ayudante',
          fullName: 'Ayudante de Almacén',
          role: UserRole.warehouseAssistant,
          pinHash: AppUser.hashPin('ayudante', '1234'),
          isActive: true,
          createdBy: 'sistema',
          createdAt: timestamp,
          updatedAt: timestamp,
        ),
      ];

  static List<Product> initialProducts(String timestamp) {
    Product fert(String name, String presentation, double weight) => Product(
          name: name,
          category: 'Fertilizante',
          presentation: presentation,
          unitWeight: weight,
          presentationUnit: 'kg',
          baseUnit: 'kg',
          minStock: 0,
          currentStock: 0,
          createdAt: timestamp,
          updatedAt: timestamp,
        );

    Product agro(String name, String presentation, double liters) => Product(
          name: name,
          category: 'Agroquímico',
          presentation: presentation,
          unitWeight: liters,
          presentationUnit: 'L',
          baseUnit: 'L',
          minStock: 0,
          currentStock: 0,
          createdAt: timestamp,
          updatedAt: timestamp,
        );

    return [
      // Fertilizantes (27)
      fert('Azufertil', 'Saco', 50),
      fert('Ácido cítrico', 'Saco', 25),
      fert('Ácido bórico', 'Saco', 25),
      fert('Cal hidratada', 'Saco', 40),
      fert('Cloruro de potasio', 'Saco', 50),
      fert('Fosfato Monopotásico', 'Saco', 25),
      fert('Fosfato Monoamónico', 'Saco', 25),
      fert('Fosfato trisódico', 'Saco', 50),
      fert('Hidróxido de cobre', 'Saco', 25),
      fert('Kelkat mix', 'Saco', 25),
      fert('Kelkat zinc', 'Saco', 25),
      fert('Kelkat hierro', 'Saco', 25),
      fert('Natural WSP', 'Bolsa', 25),
      fert('Nitrato de Calcio', 'Saco', 25),
      fert('Nitrato de magnesio', 'Saco', 25),
      fert('Nitrato de amonio', 'Saco', 50),
      fert('Nitrato de potasio', 'Saco', 25),
      fert('Micro Max', 'Bolsa', 1),
      fert('Oxicloruro de cobre', 'Saco', 25),
      fert('Sulfato de Manganeso', 'Saco', 25),
      fert('Sulfato de Cobre', 'Saco', 25),
      fert('Sulfato de Potasio', 'Saco', 25),
      fert('Sulfato ferroso', 'Saco', 25),
      fert('Sulfato de Zinc', 'Saco', 25),
      fert('Tradecorp cu', 'Saco', 15),
      fert('Urea', 'Saco', 50),
      fert('Ultraferro', 'Saco', 12.5),
      // Agroquímicos (3)
      agro('Vitaris', 'Bidón', 20),
      agro('Nutrisorb', 'Bidón', 20),
      agro('Zurich', 'Bidón', 20),
    ];
  }

  static const List<Partner> initialPartners = [
    Partner(
      name: 'Ing. Mariela',
      role: 'Solicitante',
      defaultCrop: 'Cebolla',
      defaultLocation: 'Fundo Posada',
    ),
    Partner(
      name: 'Ing. Noni Nony',
      role: 'Solicitante',
      defaultCrop: 'Almácigo',
      defaultLocation: 'Fundo Cayma',
    ),
  ];

  static const List<CropItem> initialCrops = [
    CropItem(name: 'Cebolla'),
    CropItem(name: 'Almácigo'),
  ];

  static const List<FarmLocation> initialLocations = [
    FarmLocation(name: 'Fundo Cayma'),
    FarmLocation(name: 'Fundo Posada'),
  ];
}
